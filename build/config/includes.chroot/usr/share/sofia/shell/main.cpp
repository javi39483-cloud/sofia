// Sofia Shell host (Task 5): Qt5 QML window + bridge to sofia-launch.
// Compiled to /usr/bin/sofia-shell inside the bookworm chroot by hook
// 0997 (build-time qtdeclarative5-dev/g++ are purged there; only the
// Qt5 runtime libraries already shipped by Plasma remain).
// Bridge contract (no shell anywhere):
//   launchApp(id)  -> QProcess::startDetached("sofia-launch", {id})
//   startFileSearch(q) -> async find(1) argv scan, fileSearchFinished(JSON)
//   fileSize/localFileUrl/openLocalFile/readTextFile/writeTextFile/
//   documentsDir() -> local file helpers (home-confined reads/writes)
//   toggleMute()   -> pactl set-sink-mute @DEFAULT_SINK@ toggle, then re-read
//   toggleWifi()   -> nmcli radio wifi toggle, then re-read
//   homeMode/theme/welcomeSeen prefs + theme tokens (fusion home):
//     shell.json {homeMode: tv|fusion|classic, theme: <id>,
//     welcomeSeen: bool, accent: #RRGGBB}; legacy tvHome migrates
//     silently (true->tv, false->classic, theme amanecer-sofia,
//     synthetic welcomeSeen). getThemeTokens()/listThemes() resolve
//     /usr/share/sofia/themes + ~/.local/share/sofia/themes packs
//     (data only; python helper /usr/share/sofia/tools/sofia_theme.py).
// State strings are read back from the real tools after every action.
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickImageProvider>
#include <QIcon>
#include <QPixmap>
#include <QFile>
#include <QFileInfo>
#include <QDir>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QObject>
#include <QStringList>
#include <QDebug>
#include <QStandardPaths>
#include <QDesktopServices>
#include <QTimer>
#include <QRegularExpression>
#include <QProcessEnvironment>
#include <QStorageInfo>
#include <QDateTime>
#include <QDirIterator>
#include <QMap>
#include <unistd.h>
#include <algorithm>

// Provides image://icon/<name> for QML Image elements (a plain
// QGuiApplication does not register this provider; proven on host
// Xvfb 2026-12-11: "Invalid image provider: image://icon/...").
// Resolution goes through the freedesktop theme (breeze in the guest
// image when present, else the default hicolor chain).
class IconProvider : public QQuickImageProvider {
public:
    IconProvider() : QQuickImageProvider(QQuickImageProvider::Pixmap) {}

    QPixmap requestPixmap(const QString &id, QSize *size,
                          const QSize &requestedSize) override {
        QIcon icon = QIcon::fromTheme(id);
        if (icon.isNull()) return QPixmap();
        int s = 48;
        if (requestedSize.isValid()) {
            s = qMin(requestedSize.width(), requestedSize.height());
            if (s <= 0) s = 48;
        }
        QPixmap pm = icon.pixmap(s);
        if (size) *size = pm.size();
        return pm;
    }
};

class Bridge : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString muteState READ muteState NOTIFY muteStateChanged)
    Q_PROPERTY(QString wifiState READ wifiState NOTIFY wifiStateChanged)
    Q_PROPERTY(bool muted READ muted NOTIFY muteStateChanged)
    Q_PROPERTY(bool wifiOn READ wifiOn NOTIFY wifiStateChanged)
    // Task 12: preset from --ia-context/--ia-preset/--ia-file CLI args
    // (Dolphin servicemenus + Notas launch the Shell with these).
    Q_PROPERTY(QString iaContext READ iaContext NOTIFY iaContextChanged)
    Q_PROPERTY(QString iaPreset READ iaPreset NOTIFY iaPresetChanged)
    Q_PROPERTY(bool iaPageRequested READ iaPageRequested NOTIFY iaPageRequestedChanged)
    // tvOS shell: perf tier for QML (basic|balanced|high).
    Q_PROPERTY(QString perfTier READ perfTier NOTIFY perfTierChanged)
    // Desktop-tab tools availability (gio trash / wmctrl windows).
    Q_PROPERTY(bool gioAvailable READ gioAvailable NOTIFY gioAvailableChanged)
    Q_PROPERTY(bool wmctrlAvailable READ wmctrlAvailable NOTIFY gioAvailableChanged)
    // Modo TV al iniciar: persistent pref (~/.config/sofia/shell.json,
    // default true) + --tv-home CLI request (autostart entry).
    Q_PROPERTY(bool tvHome READ tvHome NOTIFY tvHomeChanged)
    Q_PROPERTY(bool tvHomeRequested READ tvHomeRequested NOTIFY tvHomeRequestedChanged)
    // Fusion home prefs (DESIGN SS5/SS11/SS12): homeMode is "" when
    // undecided (first run -> welcome); theme defaults to the builtin
    // "amanecer-sofia" token set; requestedHomeMode mirrors the
    // --tv-home/--fusion-home/--classic-home CLI request.
    Q_PROPERTY(QString homeMode READ homeMode NOTIFY homeModeChanged)
    Q_PROPERTY(QString theme READ theme NOTIFY themeChanged)
    Q_PROPERTY(bool welcomeSeen READ welcomeSeen NOTIFY welcomeSeenChanged)
    Q_PROPERTY(QString requestedHomeMode READ requestedHomeMode
               NOTIFY requestedHomeModeChanged)
    // One-shot view label from SOFIA_VIEW_TOAST_LABEL env (set by
    // the Ctrl+Alt+V helper when it launches this Shell in a new
    // mode); empty for normal launches. Never emitted after load.
    Q_PROPERTY(QString viewToastLabel READ viewToastLabel NOTIFY viewToastLabelChanged)
public:
    explicit Bridge(QObject *parent = nullptr) : QObject(parent) {
        m_viewToastLabel = QString::fromUtf8(qgetenv("SOFIA_VIEW_TOAST_LABEL"));
        loadHomePrefs();
        m_perfTier = detectPerfTier();
        m_gioAvailable = !QStandardPaths::findExecutable(QStringLiteral("gio")).isEmpty();
        m_wmctrlAvailable = !QStandardPaths::findExecutable(QStringLiteral("wmctrl")).isEmpty();
        qDebug() << "sofia-shell: perfTier" << m_perfTier
                 << "gio=" << m_gioAvailable << "wmctrl=" << m_wmctrlAvailable;
        m_searchTimer = new QTimer(this);
        m_searchTimer->setSingleShot(true);
        connect(m_searchTimer, &QTimer::timeout, this, [this]() {
            // Timeout: kill the running find; its finished handler then
            // emits whatever partial output was collected (bounded).
            if (m_searchProc) m_searchProc->kill();
        });
        m_aiTimer = new QTimer(this);
        m_aiTimer->setSingleShot(true);
        connect(m_aiTimer, &QTimer::timeout, this, [this]() {
            if (m_aiProc) m_aiProc->kill();
        });
    }

    QString iaContext() const { return m_iaContext; }
    QString iaPreset() const { return m_iaPreset; }
    QString perfTier() const { return m_perfTier; }
    bool gioAvailable() const { return m_gioAvailable; }
    bool wmctrlAvailable() const { return m_wmctrlAvailable; }
    bool tvHome() const { return m_tvHome; }
    bool tvHomeRequested() const { return m_tvHomeRequested; }
    QString homeMode() const { return m_homeMode; }
    QString theme() const { return m_theme; }
    bool welcomeSeen() const { return m_welcomeSeen; }
    QString requestedHomeMode() const { return m_requestedHomeMode; }
    QString viewToastLabel() const { return m_viewToastLabel; }

    // Fresh read of the saved homeMode (external writers: the
    // Ctrl+Alt+V helper). Legacy tvHome maps when homeMode absent.
    Q_INVOKABLE QString readHomeMode() const {
        const QJsonObject o = readPrefObject();
        const QString m = o.value(QStringLiteral("homeMode")).toString();
        if (isHomeMode(m)) return m;
        const QJsonValue legacy = o.value(QStringLiteral("tvHome"));
        if (legacy.isBool())
            return legacy.toBool() ? QStringLiteral("tv") : QStringLiteral("classic");
        return QString();
    }
    void setRequestedHomeMode(const QString &v) {
        if (m_requestedHomeMode == v) return;
        m_requestedHomeMode = v;
        emit requestedHomeModeChanged();
        setTvHomeRequested(v == QStringLiteral("tv"));
    }
    bool iaPageRequested() const { return m_iaPageRequested; }
    void setIaPageRequested(bool v) {
        if (m_iaPageRequested == v) return;
        m_iaPageRequested = v;
        emit iaPageRequestedChanged();
    }
    void setTvHomeRequested(bool v) {
        if (m_tvHomeRequested == v) return;
        m_tvHomeRequested = v;
        emit tvHomeRequestedChanged();
    }

    // Legacy compat: the old {"tvHome": bool} toggle now writes the
    // homeMode it always meant (SS5). The legacy key is read-only
    // during migration and is no longer written by new pref writes
    // (an existing key is preserved untouched in the merged object).
    Q_INVOKABLE bool setTvHomePref(bool v) {
        return setHomeModePref(v ? QStringLiteral("tv")
                                 : QStringLiteral("classic"));
    }

    Q_INVOKABLE bool setHomeModePref(const QString &mode) {
        if (!isHomeMode(mode)) return false;
        QJsonObject o = readPrefObject();
        o.insert(QStringLiteral("homeMode"), mode);
        if (!writePrefObject(o)) return false;
        applyHomeMode(mode);
        return true;
    }

    // Personalizar tab setters: explicit user actions only; every
    // write goes through the atomic snapshot-then-rename pref path.
    Q_INVOKABLE bool setIconShapePref(const QString &shape) {
        if (shape != QStringLiteral("squircle")
            && shape != QStringLiteral("circle")
            && shape != QStringLiteral("square")) return false;
        QJsonObject o = readPrefObject();
        o.insert(QStringLiteral("iconShape"), shape);
        return writePrefObject(o);
    }

    Q_INVOKABLE bool setDockStylePref(const QString &style) {
        if (style != QStringLiteral("glass")
            && style != QStringLiteral("solid")
            && style != QStringLiteral("transparent")) return false;
        QJsonObject o = readPrefObject();
        o.insert(QStringLiteral("dockStyle"), style);
        return writePrefObject(o);
    }

    Q_INVOKABLE bool setIconSizePref(const QString &size) {
        if (size != QStringLiteral("small")
            && size != QStringLiteral("medium")
            && size != QStringLiteral("large")) return false;
        QJsonObject o = readPrefObject();
        o.insert(QStringLiteral("iconSize"), size);
        return writePrefObject(o);
    }

    Q_INVOKABLE bool setWidgetPref(const QString &key, bool on) {
        if (key != QStringLiteral("clock")
            && key != QStringLiteral("storage")
            && key != QStringLiteral("media")) return false;
        QJsonObject o = readPrefObject();
        QJsonObject w = o.value(QStringLiteral("widgets")).toObject();
        w.insert(key, on);
        o.insert(QStringLiteral("widgets"), w);
        return writePrefObject(o);
    }

    Q_INVOKABLE bool setAccentPref(const QString &hex) {
        if (!isHexColor(hex)) return false;
        QJsonObject o = readPrefObject();
        o.insert(QStringLiteral("accent"), hex);
        return writePrefObject(o);
    }

    Q_INVOKABLE QString readPrefJson() const {
        return jsonCompact(QJsonDocument(readPrefObject()));
    }

    Q_INVOKABLE QString deriveAccent(const QString &path) const {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_theme.py"),
             QStringLiteral("derive-accent"), path}, rc, 15000);
        if (rc != 0) return QString();
        const QJsonObject o = QJsonDocument::fromJson(out.toUtf8()).object();
        const QString acc = o.value(QStringLiteral("accent")).toString();
        return isHexColor(acc) ? acc : QString();
    }

    // Theme import: the helper validates first (manifest schema,
    // zip-slip, file allowlist, size caps; themes are data only)
    // and only then installs; a rejected import leaves the
    // current theme untouched.
    Q_INVOKABLE QString importTheme(const QString &path) const {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_theme.py"),
             QStringLiteral("import"), path}, rc, 60000);
        QJsonObject o = QJsonDocument::fromJson(out.toUtf8()).object();
        if (o.isEmpty()) {
            o.insert(QStringLiteral("ok"), false);
            o.insert(QStringLiteral("error"),
                     QStringLiteral("import rc=%1").arg(rc));
        }
        return jsonCompact(QJsonDocument(o));
    }

    // Theme pref only (gallery Aplicar path): validated against the
    // packs on disk; unknown/broken ids fall back to the builtin
    // default instead of persisting a dangling id.
    Q_INVOKABLE bool setThemePref(const QString &id) {
        const QString tid = themeExists(id)
                                ? id
                                : QStringLiteral("amanecer-sofia");
        QJsonObject o = readPrefObject();
        o.insert(QStringLiteral("theme"), tid);
        const QJsonObject tok = tokensForId(tid, false);
        const QString acc = tok.value(QStringLiteral("accent")).toString();
        if (isHexColor(acc))
            o.insert(QStringLiteral("accent"), acc);
        if (!writePrefObject(o)) return false;
        if (m_theme != tid) {
            m_theme = tid;
            emit themeChanged();
        }
        return true;
    }

    // Welcome finish (SS12.4): one atomic write of homeMode + theme
    // + welcomeSeen:true, with a timestamped snapshot of the prior
    // shell.json first (same safety pattern as the ops flow).
    Q_INVOKABLE bool applyWelcomePrefs(const QString &mode,
                                       const QString &themeId) {
        if (!isHomeMode(mode)) return false;
        const QString tid = themeExists(themeId)
                                ? themeId
                                : QStringLiteral("amanecer-sofia");
        QJsonObject o = readPrefObject();
        o.insert(QStringLiteral("homeMode"), mode);
        o.insert(QStringLiteral("theme"), tid);
        o.insert(QStringLiteral("welcomeSeen"), true);
        const QJsonObject tok = tokensForId(tid, false);
        const QString acc = tok.value(QStringLiteral("accent")).toString();
        if (isHexColor(acc))
            o.insert(QStringLiteral("accent"), acc);
        if (!writePrefObject(o)) return false;
        applyHomeMode(mode);
        if (m_theme != tid) {
            m_theme = tid;
            emit themeChanged();
        }
        if (!m_welcomeSeen) {
            m_welcomeSeen = true;
            emit welcomeSeenChanged();
        }
        return true;
    }

    // Resolved tokens for the currently saved theme (SS11.7): accent
    // (= saved accent pref, else accentSeed, else first shelf stop),
    // accent2, shelfStops, icon radius factor, dock style, widget
    // opacity, radius/font scales, absolute wallpaper path (""
    // when the pack has none). Unknown saved id -> builtin default
    // tokens with "fallback":true (honest status, no broken paint).
    Q_INVOKABLE QString getThemeTokens() const {
        return jsonCompact(QJsonDocument(tokensForId(m_theme, true)));
    }

    // Tokens for any pack id (welcome/gallery preview; the saved
    // accent pref is ignored so the preview shows the pack itself).
    Q_INVOKABLE QString getThemeTokensFor(const QString &id) const {
        return jsonCompact(QJsonDocument(tokensForId(id, false)));
    }

    Q_INVOKABLE QString listThemes() const {
        QJsonArray arr;
        const auto seen = collectThemeDirs();
        for (auto it = seen.constBegin(); it != seen.constEnd(); ++it) {
            QJsonObject m;
            QString dir;
            if (!readThemePack(it.value(), it.key(), &m, &dir)) continue;
            QJsonObject e = tokensForManifest(m, dir, it.key(), false);
            e.insert(QStringLiteral("builtin"),
                     dir.startsWith(QStringLiteral("/usr/share/sofia/themes/")));
            arr.append(e);
        }
        return jsonCompact(QJsonDocument(arr));
    }
    void setIaContext(const QString &v) {
        if (m_iaContext == v) return;
        m_iaContext = v;
        emit iaContextChanged();
    }
    void setIaPreset(const QString &v) {
        if (m_iaPreset == v) return;
        m_iaPreset = v;
        emit iaPresetChanged();
    }

    QString muteState() const { return m_muteState; }
    QString wifiState() const { return m_wifiState; }
    bool muted() const { return m_muted; }
    bool wifiOn() const { return m_wifiOn; }

    Q_INVOKABLE void launchApp(const QString &id) {
        if (id.isEmpty()) return;
        bool ok = QProcess::startDetached(QStringLiteral("sofia-launch"),
                                          QStringList{id});
        qDebug() << "sofia-shell: launchApp" << id << "started=" << ok;
    }

    Q_INVOKABLE void refreshStates() {
        updateMute();
        updateWifi();
    }

    Q_INVOKABLE void toggleMute() {
        int rc = -1;
        runCapture(QStringLiteral("pactl"),
                   {QStringLiteral("set-sink-mute"),
                    QStringLiteral("@DEFAULT_SINK@"),
                    QStringLiteral("toggle")}, rc, 6000);
        updateMute();
    }

    // Local file search (AI-hooks round, Task 6/7 quality pass): runs
    // find(1) over the home directory with an argv array (no shell),
    // ASYNC (QProcess finished signal; the UI never blocks), 3.5s
    // timeout kill, hidden top-level trees pruned via a real -prune
    // expression. Glob metacharacters in the query (* ? [ \ !) are
    // backslash-escaped so they match literally in -iname. Results
    // arrive via fileSearchFinished as compact JSON:
    // [{"name": "...", "path": "absolute/path"}, ...] capped at 12.
    // This is a plain local scan, not AI; the shell labels it honestly.
    Q_INVOKABLE void startFileSearch(const QString &query) {
        QString q = query.simplified();
        if (q.isEmpty()) {
            emit fileSearchFinished(QStringLiteral("[]"));
            return;
        }
        QString esc;
        for (const QChar &c : q) {
            if (c == QLatin1Char('*') || c == QLatin1Char('?') ||
                c == QLatin1Char('[') || c == QLatin1Char('\\') ||
                c == QLatin1Char('!'))
                esc += QLatin1Char('\\');
            esc += c;
        }
        QString home = QDir::homePath();
        QStringList args;
        args << home
             << QStringLiteral("(") << QStringLiteral("-path")
             << (home + QStringLiteral("/.*"))
             << QStringLiteral(")") << QStringLiteral("-prune")
             << QStringLiteral("-o")
             << QStringLiteral("-type") << QStringLiteral("f")
             << QStringLiteral("-iname") << ("*" + esc + "*")
             << QStringLiteral("-print");
        const int seq = ++m_searchSeq;
        m_activeSeq = seq;
        if (m_searchProc) m_searchProc->kill();
        QProcess *p = new QProcess(this);
        m_searchProc = p;
        connect(p,
                static_cast<void (QProcess::*)(int, QProcess::ExitStatus)>(
                    &QProcess::finished),
                this,
                [this, p, seq](int, QProcess::ExitStatus) {
                    onSearchFinished(p, seq);
                });
        p->start(QStringLiteral("find"), args);
        m_searchTimer->start(3500);
    }

    // --- Small file helpers for the shell QML and the Sofia apps ---
    // All local, no shell. Paths with spaces/'#' are handled by
    // QUrl::fromLocalFile on this side, never by QML string concat.

    Q_INVOKABLE qint64 fileSize(const QString &path) const {
        return QFileInfo(path).size();
    }

    Q_INVOKABLE QString localFileUrl(const QString &path) const {
        return QString::fromUtf8(QUrl::fromLocalFile(path).toEncoded());
    }

    Q_INVOKABLE bool openLocalFile(const QString &path) {
        return QDesktopServices::openUrl(QUrl::fromLocalFile(path));
    }

    Q_INVOKABLE QString homeDir() const { return QDir::homePath(); }

    // XDG Documents dir (QStandardPaths reads user-dirs.dirs, so the
    // es_ES "~/Documentos" wins); fallbacks: ~/Documentos, ~/Documents.
    Q_INVOKABLE QString documentsDir() const {
        QString d = QStandardPaths::writableLocation(
            QStandardPaths::DocumentsLocation);
        if (!d.isEmpty() && QDir(d).exists()) return d;
        QString home = QDir::homePath();
        if (QDir(home + QStringLiteral("/Documentos")).exists())
            return home + QStringLiteral("/Documentos");
        return home + QStringLiteral("/Documents");
    }

    Q_INVOKABLE QString readTextFile(const QString &path) const {
        if (!path.startsWith(QDir::homePath())) return QString();
        QFile f(path);
        if (!f.open(QIODevice::ReadOnly)) return QString();
        if (f.size() > 1048576) return QString();
        return QString::fromUtf8(f.readAll());
    }

    Q_INVOKABLE bool writeTextFile(const QString &path,
                                   const QString &content) const {
        if (!path.startsWith(QDir::homePath())) return false;
        QDir().mkpath(QFileInfo(path).absolutePath());
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return false;
        return f.write(content.toUtf8()) >= 0;
    }

    // --- SofIA (Task 12): resident OpenCode proposes ops JSON only;
    // sofia_ops.py is the only apply path (validate+snapshot+apply).
    // No shell anywhere: every process is argv-array QProcess.

    static QString stripAnsi(const QString &s) {
        static const QRegularExpression re(
            QStringLiteral("\x1b\\[[0-9;]*[A-Za-z]"));
        return QString(s).remove(re);
    }

    Q_INVOKABLE QString sofiaAiStatus() const {
        const QString binPath = QStringLiteral("/usr/bin/opencode");
        const bool present = QFileInfo(binPath).isExecutable();
        QString version;
        if (present) {
            int rc = -1;
            version = runCapture(binPath, {QStringLiteral("--version")}, rc, 8000);
            version = version.split(QLatin1Char('\n')).value(0).trimmed();
            if (version.startsWith(QStringLiteral("opencode ")))
                version = version.mid(9);
        }
        // Configured model? (names only; NEVER key values anywhere here)
        QString model;
        const QStringList cfgPaths = {
            QDir::homePath() + QStringLiteral("/.config/opencode/opencode.jsonc"),
            QDir::homePath() + QStringLiteral("/.config/opencode/opencode.json"),
            QStringLiteral("/etc/opencode/opencode.jsonc")};
        static const QRegularExpression modelRe(
            QStringLiteral("\"model\"\\s*:\\s*\"([^\"]+)\""));
        for (const QString &p : cfgPaths) {
            QFile f(p);
            if (!f.open(QIODevice::ReadOnly)) continue;
            const QString text = QString::fromUtf8(f.readAll());
            const QRegularExpressionMatch m = modelRe.match(text);
            if (m.hasMatch()) { model = m.captured(1); break; }
        }
        static const char *keyEnvs[] = {
            "OPENCODE_API_KEY", "ANTHROPIC_API_KEY", "OPENAI_API_KEY",
            "GOOGLE_GENERATIVE_AI_API_KEY", "GEMINI_API_KEY", "GROQ_API_KEY",
            "XAI_API_KEY", "MISTRAL_API_KEY", "DEEPSEEK_API_KEY"};
        bool keyPresent = false;
        for (const char *e : keyEnvs) {
            if (!qEnvironmentVariable(e).isEmpty()) { keyPresent = true; break; }
        }
        const QFileInfo db(QDir::homePath()
                           + QStringLiteral("/.local/share/opencode/opencode.db"));
        const bool authStore = db.exists() && db.size() > 0;
        QJsonObject o;
        o.insert(QStringLiteral("binaryPresent"), present);
        o.insert(QStringLiteral("binaryPath"), binPath);
        o.insert(QStringLiteral("version"), version);
        o.insert(QStringLiteral("modelConfigured"), !model.isEmpty());
        o.insert(QStringLiteral("model"), model);
        o.insert(QStringLiteral("keyPresent"), keyPresent);
        o.insert(QStringLiteral("authStorePresent"), authStore);
        // With no model configured, OpenCode v2.5.1 falls back to its
        // built-in free default model (observed in spike: big-pickle);
        // that still needs network. Reported honestly, not as a key.
        o.insert(QStringLiteral("freeModelDefault"), model.isEmpty() && present);
        return QString::fromUtf8(
            QJsonDocument(o).toJson(QJsonDocument::Compact));
    }

    // Async: result arrives via sofiaAiProposalFinished(json) with
    // {ok, ops, diffText} or {ok:false, error, raw}. 120s timeout kill.
    Q_INVOKABLE void sofiaAiPropose(const QString &request,
                                     const QString &contextDir) {
        const QString req = request.trimmed();
        auto emitErr = [this](const QString &code, const QString &msg) {
            QJsonObject o;
            o.insert(QStringLiteral("ok"), false);
            o.insert(QStringLiteral("code"), code);
            o.insert(QStringLiteral("error"), msg);
            emit sofiaAiProposalFinished(QString::fromUtf8(
                QJsonDocument(o).toJson(QJsonDocument::Compact)));
        };
        if (req.isEmpty()) { emitErr(QStringLiteral("empty-request"),
                                     QStringLiteral("Escribi un pedido primero.")); return; }
        const QString binPath = QStringLiteral("/usr/bin/opencode");
        if (!QFileInfo(binPath).isExecutable()) {
            emitErr(QStringLiteral("no-binary"),
                    QStringLiteral("OpenCode no esta instalado en esta imagen. "
                                   "La IA generativa no esta disponible; quedan la "
                                   "busqueda local y el resumen local de la Shell."));
            return;
        }
        QString ctx = contextDir.trimmed();
        if (ctx.isEmpty() || !QDir(ctx).exists()) ctx = QDir::homePath();
        if (m_aiProc) { m_aiProc->kill(); m_aiProc->deleteLater(); m_aiProc = nullptr; }
        QProcess *p = new QProcess(this);
        m_aiProc = p;
        m_aiContextDir = ctx;
        p->setWorkingDirectory(ctx);
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert(QStringLiteral("OPENCODE_DISABLE_AUTOUPDATE"), QStringLiteral("1"));
        p->setProcessEnvironment(env);
        const QString message = req
            + QStringLiteral("\nContexto: la carpeta actual del usuario es ")
            + ctx + QStringLiteral(". Responde solo con el JSON de ops.");
        connect(p,
                static_cast<void (QProcess::*)(int, QProcess::ExitStatus)>(
                    &QProcess::finished),
                this,
                [this, p](int, QProcess::ExitStatus) { onAiFinished(p); });
        p->start(binPath,
                 {QStringLiteral("run"), QStringLiteral("--standalone"),
                  QStringLiteral("--agent"), QStringLiteral("sofia-constructora"),
                  message});
        m_aiTimer->start(120000);
    }

    Q_INVOKABLE QString sofiaAiApply(const QString &proposalJson) {
        const QJsonDocument doc = QJsonDocument::fromJson(
            proposalJson.toUtf8());
        if (doc.isNull()) {
            return QStringLiteral("{\"ok\":false,\"error\":\"Propuesta invalida (no es JSON).\"}");
        }
        const QString path = writeSofiaTemp(QStringLiteral("pending-proposal.json"),
                                            proposalJson);
        if (path.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"No se pudo guardar la propuesta.\"}");
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_ops.py"),
             QStringLiteral("apply"), path}, rc, 120000);
        if (out.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"El motor de operaciones no respondio.\"}");
        return out;
    }

    Q_INVOKABLE QString sofiaAiUndoLast() {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_ops.py"),
             QStringLiteral("undo"), QStringLiteral("--last")}, rc, 60000);
        if (out.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"El motor de operaciones no respondio.\"}");
        return out;
    }

    Q_INVOKABLE QString sofiaPackPlan(const QString &path) {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_pack.py"),
             QStringLiteral("import"), path, QStringLiteral("--plan")}, rc, 60000);
        if (out.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"No se pudo leer el pack (revisa la ruta).\"}");
        return out;
    }

    Q_INVOKABLE QString sofiaPackImport(const QString &path) {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_pack.py"),
             QStringLiteral("import"), path, QStringLiteral("--apply")}, rc, 120000);
        if (out.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"El importador no respondio.\"}");
        return out;
    }

    // --- Teach-by-example (Task 12 addition): deterministic in
    // sofia_ops.py (no agent). Start captures a baseline index;
    // Stop previews the generalized skill (nothing saved yet);
    // Save activates it; Imitate instantiates its receta ops for
    // the chosen folder as a normal proposal (diff -> Aplicar).

    Q_INVOKABLE QString sofiaTeachStart() {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_ops.py"),
             QStringLiteral("teach-start")}, rc, 120000);
        if (out.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"El motor de enseñanza no respondió.\"}");
        const QJsonDocument doc = QJsonDocument::fromJson(out.toUtf8());
        if (doc.isObject())
            m_teachDir = doc.object().value(QStringLiteral("teach_dir")).toString();
        return out;
    }

    Q_INVOKABLE QString sofiaTeachStop(const QString &name) {
        if (m_teachDir.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"Primero toca «Empezar a enseñar».\"}");
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_ops.py"),
             QStringLiteral("teach-stop"), m_teachDir,
             QStringLiteral("--name"), name}, rc, 120000);
        if (out.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"El motor de enseñanza no respondió.\"}");
        return out;
    }

    Q_INVOKABLE QString sofiaTeachSave() {
        if (m_teachDir.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"Sin enseñanza en curso para guardar.\"}");
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_ops.py"),
             QStringLiteral("teach-save"), m_teachDir}, rc, 60000);
        if (out.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"El motor de enseñanza no respondió.\"}");
        return out;
    }

    Q_INVOKABLE QString sofiaTeachList() {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_ops.py"),
             QStringLiteral("teach-list")}, rc, 60000);
        if (out.isEmpty())
            return QStringLiteral("{\"ok\":false,\"skills\":[]}");
        return out;
    }

    Q_INVOKABLE QString sofiaTeachImitate(const QString &skill,
                                          const QString &carpeta) {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_ops.py"),
             QStringLiteral("imitate"), skill, carpeta}, rc, 120000);
        if (out.isEmpty())
            return QStringLiteral("{\"ok\":false,\"error\":\"El motor de imitación no respondió.\"}");
        return out;
    }

    // Used by Sofia apps (e.g. Notas) to open this Shell on the IA page.
    Q_INVOKABLE bool openIaPanel(const QString &context,
                                 const QString &preset) {
        QStringList args;
        if (!context.isEmpty())
            args << (QStringLiteral("--ia-context=") + context);
        if (!preset.isEmpty())
            args << (QStringLiteral("--ia-preset=") + preset);
        return QProcess::startDetached(QStringLiteral("/usr/bin/sofia-shell"), args);
    }

    Q_INVOKABLE void toggleWifi() {
        // Verified in guest: `nmcli radio wifi toggle` is invalid in
        // NetworkManager 1.40 (bookworm); the real syntax is on/off.
        updateWifi();
        int rc = -1;
        runCapture(QStringLiteral("nmcli"),
                   {QStringLiteral("radio"), QStringLiteral("wifi"),
                    m_wifiOn ? QStringLiteral("off") : QStringLiteral("on")},
                   rc, 8000);
        updateWifi();
    }

    // --- Bridge additions (settings pages): argv-only wrappers.
    // Pipe-delimited list entries keep QML parsing trivial; any
    // '|' inside a name is replaced with '/' before joining.

    Q_INVOKABLE QStringList wifiNetworks() {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("nmcli"),
            {QStringLiteral("-t"),
             QStringLiteral("-f"),
             QStringLiteral("IN-USE,SSID,SIGNAL,SECURITY"),
             QStringLiteral("dev"), QStringLiteral("wifi"),
             QStringLiteral("list"), QStringLiteral("--rescan"),
             QStringLiteral("yes")},
            rc, 25000);
        QStringList result;
        if (rc != 0 || out.isEmpty()) return result;
        const QStringList lines = out.split(QLatin1Char('\n'));
        for (const QString &line : lines) {
            // Terse format: ':' separates fields, "\:" is a literal
            // ':' inside a field (backslash escapes the next char).
            QStringList fields;
            QString cur;
            for (int i = 0; i < line.length(); ++i) {
                const QChar c = line.at(i);
                if (c == QLatin1Char('\\') && i + 1 < line.length()) {
                    cur += line.at(++i);
                } else if (c == QLatin1Char(':')) {
                    fields << cur;
                    cur.clear();
                } else {
                    cur += c;
                }
            }
            fields << cur;
            if (fields.size() < 4) continue;
            QString ssid = fields.at(1);
            if (ssid.isEmpty()) continue;
            ssid.replace(QLatin1Char('|'), QLatin1Char('/'));
            result << ssid + QLatin1Char('|') + fields.at(2).trimmed()
                   + QLatin1Char('|') + fields.at(3).trimmed()
                   + QLatin1Char('|') + fields.at(0).trimmed();
        }
        return result;
    }

    Q_INVOKABLE bool connectWifi(const QString &ssid,
                                 const QString &password) {
        if (ssid.isEmpty()) return false;
        QStringList args;
        args << QStringLiteral("dev") << QStringLiteral("wifi")
             << QStringLiteral("connect") << ssid;
        if (!password.isEmpty())
            args << QStringLiteral("password") << password;
        int rc = -1;
        runCapture(QStringLiteral("nmcli"), args, rc, 30000);
        return rc == 0;
    }

    Q_INVOKABLE bool bluetoothPowered() {
        int rc = -1;
        const QString out = runCapture(QStringLiteral("bluetoothctl"),
                                       {QStringLiteral("show")}, rc, 6000);
        if (rc != 0) return false;
        return out.contains(QStringLiteral("Powered: yes"));
    }

    Q_INVOKABLE void toggleBluetooth() {
        int rc = -1;
        if (bluetoothPowered()) {
            runCapture(QStringLiteral("bluetoothctl"),
                       {QStringLiteral("power"), QStringLiteral("off")},
                       rc, 8000);
        } else {
            runCapture(QStringLiteral("rfkill"),
                       {QStringLiteral("unblock"),
                        QStringLiteral("bluetooth")},
                       rc, 8000);
            runCapture(QStringLiteral("bluetoothctl"),
                       {QStringLiteral("power"), QStringLiteral("on")},
                       rc, 8000);
        }
    }

    Q_INVOKABLE QStringList bluetoothDevices() {
        int rc = -1;
        runCapture(QStringLiteral("bluetoothctl"),
                   {QStringLiteral("--timeout"), QStringLiteral("10"),
                    QStringLiteral("scan"), QStringLiteral("on")},
                   rc, 15000);
        static const QRegularExpression macRe(
            QStringLiteral("^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$"));
        QStringList result;
        QStringList seen;
        const auto parseLines = [&](const QString &output) {
            const QStringList lines = output.split(QLatin1Char('\n'));
            for (const QString &line : lines) {
                const QString t = line.trimmed();
                if (!t.startsWith(QStringLiteral("Device "))) continue;
                const QString rest = t.mid(7).trimmed();
                const int sp = rest.indexOf(QLatin1Char(' '));
                const QString mac = (sp < 0) ? rest : rest.left(sp);
                const QString name =
                    (sp < 0) ? QString() : rest.mid(sp + 1).trimmed();
                if (!macRe.match(mac).hasMatch()) continue;
                if (seen.contains(mac)) continue;
                seen << mac;
                QString nm = name;
                nm.replace(QLatin1Char('|'), QLatin1Char('/'));
                result << mac + QLatin1Char('|') + nm;
            }
        };
        const QString paired = runCapture(
            QStringLiteral("bluetoothctl"),
            {QStringLiteral("devices"), QStringLiteral("Paired")},
            rc, 8000);
        parseLines(paired);
        const QString devices = runCapture(QStringLiteral("bluetoothctl"),
                                           {QStringLiteral("devices")},
                                           rc, 8000);
        parseLines(devices);
        return result;
    }

    Q_INVOKABLE bool bluetoothConnect(const QString &mac) {
        static const QRegularExpression macRe(
            QStringLiteral("^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$"));
        if (!macRe.match(mac).hasMatch()) return false;
        int rc = -1;
        runCapture(QStringLiteral("bluetoothctl"),
                   {QStringLiteral("trust"), mac}, rc, 8000);
        runCapture(QStringLiteral("bluetoothctl"),
                   {QStringLiteral("connect"), mac}, rc, 15000);
        return rc == 0;
    }

    Q_INVOKABLE bool bluetoothDisconnect(const QString &mac) {
        static const QRegularExpression macRe(
            QStringLiteral("^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$"));
        if (!macRe.match(mac).hasMatch()) return false;
        int rc = -1;
        runCapture(QStringLiteral("bluetoothctl"),
                   {QStringLiteral("disconnect"), mac}, rc, 8000);
        return rc == 0;
    }

    Q_INVOKABLE QStringList audioSinks() {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("pactl"),
            {QStringLiteral("list"), QStringLiteral("short"),
             QStringLiteral("sinks")},
            rc, 6000);
        int rc2 = -1;
        const QString def = runCapture(QStringLiteral("pactl"),
                                       {QStringLiteral("get-default-sink")},
                                       rc2, 6000);
        QString defName = (rc2 == 0) ? def.trimmed() : QString();
        defName.replace(QLatin1Char('|'), QLatin1Char('/'));
        QStringList result;
        const QStringList lines = out.split(QLatin1Char('\n'));
        for (const QString &line : lines) {
            const QStringList parts = line.split(QLatin1Char('\t'));
            if (parts.size() < 2) continue;
            QString name = parts.at(1).trimmed();
            if (name.isEmpty()) continue;
            name.replace(QLatin1Char('|'), QLatin1Char('/'));
            result << name + QLatin1Char('|')
                   + ((name == defName) ? QStringLiteral("1")
                                        : QStringLiteral("0"));
        }
        return result;
    }

    Q_INVOKABLE QStringList audioSources() {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("pactl"),
            {QStringLiteral("list"), QStringLiteral("short"),
             QStringLiteral("sources")},
            rc, 6000);
        int rc2 = -1;
        const QString def = runCapture(QStringLiteral("pactl"),
                                       {QStringLiteral("get-default-source")},
                                       rc2, 6000);
        QString defName = (rc2 == 0) ? def.trimmed() : QString();
        defName.replace(QLatin1Char('|'), QLatin1Char('/'));
        QStringList result;
        const QStringList lines = out.split(QLatin1Char('\n'));
        for (const QString &line : lines) {
            const QStringList parts = line.split(QLatin1Char('\t'));
            if (parts.size() < 2) continue;
            QString name = parts.at(1).trimmed();
            if (name.isEmpty()) continue;
            if (name.endsWith(QStringLiteral(".monitor"))) continue;
            name.replace(QLatin1Char('|'), QLatin1Char('/'));
            result << name + QLatin1Char('|')
                   + ((name == defName) ? QStringLiteral("1")
                                        : QStringLiteral("0"));
        }
        return result;
    }

    Q_INVOKABLE bool setAudioSink(const QString &name) {
        if (name.isEmpty() || name.contains(QLatin1Char('\n'))
            || name.contains(QLatin1Char('\r')))
            return false;
        int rc = -1;
        runCapture(QStringLiteral("pactl"),
                   {QStringLiteral("set-default-sink"), name}, rc, 6000);
        return rc == 0;
    }

    Q_INVOKABLE bool setAudioSource(const QString &name) {
        if (name.isEmpty() || name.contains(QLatin1Char('\n'))
            || name.contains(QLatin1Char('\r')))
            return false;
        int rc = -1;
        runCapture(QStringLiteral("pactl"),
                   {QStringLiteral("set-default-source"), name}, rc, 6000);
        return rc == 0;
    }

    Q_INVOKABLE QString storageDevices() {
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("lsblk"),
            {QStringLiteral("-J"), QStringLiteral("-o"),
             QStringLiteral("NAME,SIZE,TYPE,MOUNTPOINT,FSTYPE")},
            rc, 8000);
        if (rc != 0 || out.isEmpty()) return QStringLiteral("[]");
        const QJsonDocument doc = QJsonDocument::fromJson(out.toUtf8());
        if (!doc.isObject()) return QStringLiteral("[]");
        const QJsonArray top =
            doc.object().value(QStringLiteral("blockdevices")).toArray();
        if (top.isEmpty()) return QStringLiteral("[]");
        QJsonArray arr;
        QList<QJsonObject> stack;
        for (int i = top.size() - 1; i >= 0; --i)
            stack.append(top.at(i).toObject());
        while (!stack.isEmpty()) {
            const QJsonObject o = stack.takeLast();
            QString mount = o.value(QStringLiteral("mountpoint")).toString();
            if (mount.isEmpty()) {
                const QJsonArray mps =
                    o.value(QStringLiteral("mountpoints")).toArray();
                for (const QJsonValue &mv : mps) {
                    const QString mp = mv.toString();
                    if (!mp.isEmpty()) {
                        mount = mp;
                        break;
                    }
                }
            }
            const QString fstype =
                o.value(QStringLiteral("fstype")).toString();
            if (!mount.isEmpty() && mount.startsWith(QLatin1Char('/'))
                && fstype != QStringLiteral("squashfs")
                && !mount.startsWith(QStringLiteral("/snap"))) {
                const QJsonValue sv = o.value(QStringLiteral("size"));
                const QString sizeStr =
                    sv.isString()
                        ? sv.toString()
                        : (sv.isDouble() ? QString::number(sv.toDouble())
                                         : QString());
                QJsonObject e;
                e.insert(QStringLiteral("name"),
                         o.value(QStringLiteral("name")).toString());
                e.insert(QStringLiteral("size"), sizeStr);
                e.insert(QStringLiteral("type"),
                         o.value(QStringLiteral("type")).toString());
                e.insert(QStringLiteral("mount"), mount);
                e.insert(QStringLiteral("fstype"), fstype);
                arr.append(e);
            }
            const QJsonArray children =
                o.value(QStringLiteral("children")).toArray();
            for (int i = children.size() - 1; i >= 0; --i)
                stack.append(children.at(i).toObject());
        }
        return jsonCompact(QJsonDocument(arr));
    }

    Q_INVOKABLE QString weatherNow(const QString &city) {
        const QString cityArg =
            city.isEmpty() ? QStringLiteral("auto") : city;
        const QString script = QStringLiteral(
            "import sys,json,urllib.request,urllib.parse\n"
            "try:\n"
            " city=sys.argv[1] if len(sys.argv)>1 else 'auto'\n"
            " if not city:\n"
            "  city='auto'\n"
            " url='https://wttr.in/'+urllib.parse.quote(city)+'?format=j1'\n"
            " req=urllib.request.Request(url,headers={'User-Agent':'SofiaShell/1.0'})\n"
            " with urllib.request.urlopen(req,timeout=12) as r:\n"
            "  data=json.loads(r.read().decode('utf-8'))\n"
            " cc=data['current_condition'][0]\n"
            " area=data['nearest_area'][0]['areaName'][0]['value']\n"
            " out={'ok':True,'temp':str(cc.get('temp_C','')),'feels':str(cc.get('FeelsLikeC','')),'humidity':str(cc.get('humidity','')),'desc':cc['weatherDesc'][0]['value'],'area':area}\n"
            " print(json.dumps(out,ensure_ascii=False,separators=(',',':')))\n"
            "except Exception:\n"
            " print(json.dumps({'ok':False,'error':'sin datos'},ensure_ascii=False,separators=(',',':')))\n");
        int rc = -1;
        const QString out = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("-c"), script, cityArg}, rc, 20000);
        if (out.startsWith(QLatin1Char('{'))) return out;
        return QStringLiteral("{\"ok\":false,\"error\":\"sin datos\"}");
    }

    Q_INVOKABLE QString prefValue(const QString &key) {
        const QJsonObject o = readPrefObject();
        if (!o.contains(key)) return QString();
        const QJsonValue v = o.value(key);
        if (v.isString()) return v.toString();
        if (v.isBool()) return v.toBool() ? QStringLiteral("true")
                                          : QStringLiteral("false");
        if (v.isDouble()) return QString::number(v.toDouble());
        return QString();
    }

    Q_INVOKABLE bool setPrefValue(const QString &key,
                                  const QString &value) {
        static const QRegularExpression keyRe(
            QStringLiteral("^[a-zA-Z0-9_]+$"));
        if (key.isEmpty() || !keyRe.match(key).hasMatch()) return false;
        QJsonObject o = readPrefObject();
        o.insert(key, value);
        return writePrefObject(o);
    }

    Q_INVOKABLE bool openPrinters() {
        return QDesktopServices::openUrl(
            QUrl(QStringLiteral("http://localhost:631/admin")));
    }

    // --- Desktop tab ("Escritorio") + Ejecución: narrow argv-only
    // helpers. Every path is home-confined (resolveUnderHome),
    // names are sanitized to a single path component, collisions
    // get -2/-3 suffixes (never silent overwrite), trash is gio
    // only (reversible, never rm), window ids validated by regex.

    Q_INVOKABLE QString deskDirs() const {
        QJsonObject o;
        o.insert(QStringLiteral("home"), homeClean());
        o.insert(QStringLiteral("escritorio"), deskDirPath(QStringLiteral("escritorio")));
        o.insert(QStringLiteral("documentos"), deskDirPath(QStringLiteral("documentos")));
        o.insert(QStringLiteral("descargas"), deskDirPath(QStringLiteral("descargas")));
        o.insert(QStringLiteral("imagenes"), deskDirPath(QStringLiteral("imagenes")));
        o.insert(QStringLiteral("musica"), deskDirPath(QStringLiteral("musica")));
        o.insert(QStringLiteral("videos"), deskDirPath(QStringLiteral("videos")));
        return jsonCompact(QJsonDocument(o));
    }

    Q_INVOKABLE QString listDir(const QString &key, int cap) const {
        const QString dir = deskDirPath(key);
        QJsonObject rootObj;
        rootObj.insert(QStringLiteral("dir"), dir);
        QJsonArray arr;
        if (QDir(dir).exists()) {
            const int lim = (cap <= 0) ? 200 : qMin(cap, 500);
            QFileInfoList infos = QDir(dir).entryInfoList(
                QDir::AllEntries | QDir::NoDotAndDotDot, QDir::Name);
            std::sort(infos.begin(), infos.end(), [](const QFileInfo &a, const QFileInfo &b) {
                if (a.isDir() != b.isDir()) return a.isDir();
                return a.fileName().toLower() < b.fileName().toLower();
            });
            int n = 0;
            for (const QFileInfo &fi : infos) {
                if (n >= lim) break;
                const QString nm = fi.fileName();
                if (nm.startsWith(QLatin1Char('.'))) continue;
                QJsonObject e;
                e.insert(QStringLiteral("name"), nm);
                e.insert(QStringLiteral("path"), QDir::cleanPath(fi.absoluteFilePath()));
                e.insert(QStringLiteral("isDir"), fi.isDir());
                e.insert(QStringLiteral("size"), fi.isDir() ? qint64(0) : fi.size());
                e.insert(QStringLiteral("mtimeMs"), fi.lastModified().toMSecsSinceEpoch());
                const bool isDesk = nm.toLower().endsWith(QStringLiteral(".desktop"));
                e.insert(QStringLiteral("isDesktop"), isDesk);
                e.insert(QStringLiteral("ext"), fi.suffix().toLower());
                if (isDesk) {
                    QString icon;
                    QFile f(fi.absoluteFilePath());
                    if (f.open(QIODevice::ReadOnly)) {
                        const QStringList lines = QString::fromUtf8(f.readAll()).split(QLatin1Char('\n'));
                        for (const QString &ln : lines) {
                            if (ln.startsWith(QStringLiteral("Icon="))) {
                                icon = ln.mid(5).trimmed();
                                break;
                            }
                        }
                    }
                    e.insert(QStringLiteral("icon"), icon);
                }
                arr.append(e);
                ++n;
            }
        }
        rootObj.insert(QStringLiteral("entries"), arr);
        return jsonCompact(QJsonDocument(rootObj));
    }

    Q_INVOKABLE QString listRecentDocs(int limit) const {
        const int lim = (limit <= 0) ? 12 : qMin(limit, 12);
        QFileInfoList all;
        const QStringList keys = {QStringLiteral("documentos"),
                                  QStringLiteral("descargas")};
        for (const QString &k : keys) {
            const QString dir = deskDirPath(k);
            if (!QDir(dir).exists()) continue;
            const QFileInfoList infos = QDir(dir).entryInfoList(
                QDir::Files | QDir::NoDotAndDotDot);
            for (const QFileInfo &fi : infos) {
                if (fi.fileName().startsWith(QLatin1Char('.'))) continue;
                all.append(fi);
            }
        }
        std::sort(all.begin(), all.end(), [](const QFileInfo &a, const QFileInfo &b) {
            return a.lastModified() > b.lastModified();
        });
        QJsonArray arr;
        int n = 0;
        for (const QFileInfo &fi : all) {
            if (n >= lim) break;
            QJsonObject e;
            e.insert(QStringLiteral("name"), fi.fileName());
            e.insert(QStringLiteral("path"), QDir::cleanPath(fi.absoluteFilePath()));
            e.insert(QStringLiteral("size"), fi.size());
            e.insert(QStringLiteral("mtimeMs"), fi.lastModified().toMSecsSinceEpoch());
            arr.append(e);
            ++n;
        }
        return jsonCompact(QJsonDocument(QJsonArray(arr)));
    }

    Q_INVOKABLE QString statPath(const QString &path) const {
        const QString p = resolveUnderHome(path);
        QJsonObject o;
        const QFileInfo fi(p);
        if (p.isEmpty() || !fi.exists()) {
            o.insert(QStringLiteral("ok"), false);
            o.insert(QStringLiteral("error"), QStringLiteral("Fuera de la carpeta personal o inexistente."));
            return jsonCompact(QJsonDocument(o));
        }
        o.insert(QStringLiteral("ok"), true);
        o.insert(QStringLiteral("name"), fi.fileName());
        o.insert(QStringLiteral("path"), p);
        o.insert(QStringLiteral("size"), fi.isDir() ? qint64(0) : fi.size());
        o.insert(QStringLiteral("mtimeMs"), fi.lastModified().toMSecsSinceEpoch());
        o.insert(QStringLiteral("isDir"), fi.isDir());
        o.insert(QStringLiteral("type"), fi.isDir()
                                        ? QStringLiteral("Carpeta")
                                        : typeStringFor(fi.suffix().toLower()));
        return jsonCompact(QJsonDocument(o));
    }

    Q_INVOKABLE QString createTextDoc(const QString &dirKey,
                                      const QString &name) const {
        const QString dir = deskDirPath(dirKey);
        QDir().mkpath(dir);
        QString base = sanitizeName(name, QStringLiteral("Sin titulo"));
        if (base.toLower().endsWith(QStringLiteral(".txt")))
            base = base.left(base.length() - 4);
        const QString path = uniqueInDir(dir, base, QStringLiteral(".txt"));
        QFile f(path);
        QJsonObject o;
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            o.insert(QStringLiteral("ok"), false);
            o.insert(QStringLiteral("error"), QStringLiteral("No se pudo crear el documento en ") + dir + QStringLiteral("."));
            return jsonCompact(QJsonDocument(o));
        }
        const QByteArray content = QString::fromUtf8(
            "Documento nuevo\n\nEscribí acá...\n").toUtf8();
        const bool wok = f.write(content) == content.size();
        f.close();
        o.insert(QStringLiteral("ok"), wok);
        o.insert(QStringLiteral("path"), path);
        o.insert(QStringLiteral("name"), QFileInfo(path).fileName());
        if (!wok)
            o.insert(QStringLiteral("error"), QStringLiteral("No se pudo escribir el documento."));
        return jsonCompact(QJsonDocument(o));
    }

    Q_INVOKABLE QString createFolder(const QString &dirKey,
                                     const QString &name) const {
        const QString dir = deskDirPath(dirKey);
        QDir().mkpath(dir);
        const QString base = sanitizeName(name, QStringLiteral("Nueva carpeta"));
        const QString path = uniqueInDir(dir, base, QString());
        QJsonObject o;
        const bool ok = QDir().mkdir(path);
        o.insert(QStringLiteral("ok"), ok);
        o.insert(QStringLiteral("path"), path);
        o.insert(QStringLiteral("name"), QFileInfo(path).fileName());
        if (!ok)
            o.insert(QStringLiteral("error"), QStringLiteral("No se pudo crear la carpeta en ") + dir + QStringLiteral("."));
        return jsonCompact(QJsonDocument(o));
    }

    Q_INVOKABLE QString renamePath(const QString &path,
                                   const QString &newName) const {
        const QString p = resolveUnderHome(path);
        QJsonObject o;
        const QFileInfo fi(p);
        if (p.isEmpty() || !fi.exists()) {
            o.insert(QStringLiteral("ok"), false);
            o.insert(QStringLiteral("error"), QStringLiteral("El elemento ya no existe."));
            return jsonCompact(QJsonDocument(o));
        }
        const QString clean = sanitizeName(newName, QString());
        if (clean.isEmpty()) {
            o.insert(QStringLiteral("ok"), false);
            o.insert(QStringLiteral("error"), QStringLiteral("Nombre vacío o no válido."));
            return jsonCompact(QJsonDocument(o));
        }
        const QString parent = fi.absolutePath();
        if (clean == fi.fileName()) {
            o.insert(QStringLiteral("ok"), true);
            o.insert(QStringLiteral("path"), p);
            return jsonCompact(QJsonDocument(o));
        }
        QString target = parent + QLatin1Char('/') + clean;
        if (QFileInfo::exists(target)) {
            const int dot = clean.lastIndexOf(QLatin1Char('.'));
            const QString stem = (dot > 0 && !fi.isDir())
                                     ? clean.left(dot)
                                     : clean;
            const QString ext = (dot > 0 && !fi.isDir()) ? clean.mid(dot) : QString();
            int suf = 2;
            do {
                target = parent + QLatin1Char('/')
                         + stem + QStringLiteral("-%1").arg(suf++) + ext;
            } while (QFileInfo::exists(target));
        }
        const bool ok = QDir(parent).rename(fi.fileName(),
                                            QFileInfo(target).fileName());
        o.insert(QStringLiteral("ok"), ok);
        o.insert(QStringLiteral("path"), target);
        if (!ok)
            o.insert(QStringLiteral("error"), QStringLiteral("No se pudo renombrar."));
        return jsonCompact(QJsonDocument(o));
    }

    Q_INVOKABLE QString trashPath(const QString &path) const {
        const QString p = resolveUnderHome(path);
        QJsonObject o;
        // Never trash the home-dir roots themselves (Documentos,
        // Descargas, Escritorio, home, ...).
        const QStringList roots = {homeClean(),
                                   deskDirPath(QStringLiteral("escritorio")),
                                   deskDirPath(QStringLiteral("documentos")),
                                   deskDirPath(QStringLiteral("descargas")),
                                   deskDirPath(QStringLiteral("imagenes")),
                                   deskDirPath(QStringLiteral("musica")),
                                   deskDirPath(QStringLiteral("videos"))};
        if (p.isEmpty() || !QFileInfo::exists(p) || roots.contains(p)) {
            o.insert(QStringLiteral("ok"), false);
            o.insert(QStringLiteral("error"), QStringLiteral("No se puede enviar eso a la papelera."));
            return jsonCompact(QJsonDocument(o));
        }
        const QString gio = QStandardPaths::findExecutable(QStringLiteral("gio"));
        if (gio.isEmpty()) {
            o.insert(QStringLiteral("ok"), false);
            o.insert(QStringLiteral("error"), QStringLiteral("gio trash no está disponible en esta imagen; abrí Dolphin para moverlo a la Papelera."));
            return jsonCompact(QJsonDocument(o));
        }
        int rc = -1;
        runCapture(gio, {QStringLiteral("trash"), p}, rc, 8000);
        o.insert(QStringLiteral("ok"), rc == 0);
        if (rc != 0)
            o.insert(QStringLiteral("error"), QStringLiteral("gio trash falló (rc=%1).").arg(rc));
        return jsonCompact(QJsonDocument(o));
    }

    Q_INVOKABLE QString emptyTrash() const {
        const QString gio = QStandardPaths::findExecutable(QStringLiteral("gio"));
        QJsonObject o;
        if (gio.isEmpty()) {
            o.insert(QStringLiteral("ok"), false);
            o.insert(QStringLiteral("error"), QStringLiteral("gio no está disponible: no se puede vaciar la papelera desde acá."));
            return jsonCompact(QJsonDocument(o));
        }
        int rc = -1;
        runCapture(gio, {QStringLiteral("trash"), QStringLiteral("--empty")}, rc, 30000);
        o.insert(QStringLiteral("ok"), rc == 0);
        if (rc != 0)
            o.insert(QStringLiteral("error"), QStringLiteral("No se pudo vaciar la papelera (rc=%1).").arg(rc));
        return jsonCompact(QJsonDocument(o));
    }

    Q_INVOKABLE QString listWallpapers() const {
        QJsonArray arr;
        const QStringList roots = {QStringLiteral("/usr/share/wallpapers/sofia"),
                                   deskDirPath(QStringLiteral("imagenes"))};
        const QStringList exts = {QStringLiteral("png"), QStringLiteral("jpg"),
                                  QStringLiteral("jpeg"), QStringLiteral("webp")};
        QStringList seen;
        for (const QString &rootDir : roots) {
            if (!QDir(rootDir).exists()) continue;
            QDirIterator it(rootDir, QDir::Files, QDirIterator::Subdirectories);
            while (it.hasNext()) {
                const QString fp = QDir::cleanPath(it.next());
                if (!exts.contains(QFileInfo(fp).suffix().toLower())) continue;
                if (seen.contains(fp)) continue;
                seen.append(fp);
                QJsonObject e;
                e.insert(QStringLiteral("name"), QFileInfo(fp).fileName());
                e.insert(QStringLiteral("path"), fp);
                arr.append(e);
                if (arr.size() >= 40) break;
            }
            if (arr.size() >= 40) break;
        }
        return jsonCompact(QJsonDocument(arr));
    }

    Q_INVOKABLE QString homeStorage() const {
        const QStorageInfo st(QDir::homePath());
        QJsonObject o;
        if (!st.isValid()) {
            o.insert(QStringLiteral("ok"), false);
            return jsonCompact(QJsonDocument(o));
        }
        o.insert(QStringLiteral("ok"), true);
        o.insert(QStringLiteral("totalBytes"), qint64(st.bytesTotal()));
        o.insert(QStringLiteral("freeBytes"), qint64(st.bytesAvailable()));
        return jsonCompact(QJsonDocument(o));
    }

    Q_INVOKABLE bool openInDolphin(const QString &path) const {
        const QString p = resolveUnderHome(path);
        if (p.isEmpty() || !QFileInfo(p).isDir()) return false;
        return QProcess::startDetached(QStringLiteral("dolphin"),
                                       QStringList{p});
    }

    // Abrir con: allowlisted handlers only (argv arrays).
    Q_INVOKABLE bool openWithPath(const QString &path,
                                  const QString &handler) const {
        const QString p = resolveUnderHome(path);
        if (p.isEmpty() || !QFileInfo::exists(p)) return false;
        if (handler == QStringLiteral("dolphin"))
            return QProcess::startDetached(QStringLiteral("dolphin"),
                                           QStringList{p});
        if (handler == QStringLiteral("kate"))
            return QProcess::startDetached(QStringLiteral("kate"),
                                           QStringList{p});
        if (handler == QStringLiteral("wine")) {
            if (!p.toLower().endsWith(QStringLiteral(".exe"))) return false;
            return QProcess::startDetached(QStringLiteral("/usr/lib/wine/wine64"),
                                           QStringList{p});
        }
        return false;
    }

    // Creation-by-open for office docs (new unnamed document).
    Q_INVOKABLE bool launchOffice(const QString &kind) const {
        QStringList args;
        if (kind == QStringLiteral("writer"))
            args << QStringLiteral("--writer");
        else if (kind == QStringLiteral("calc"))
            args << QStringLiteral("--calc");
        else if (kind == QStringLiteral("impress"))
            args << QStringLiteral("--impress");
        else
            return false;
        return QProcess::startDetached(QStringLiteral("libreoffice"), args);
    }

    // --- Ejecución: live windows via wmctrl (X11 _NET_WM_STATE for
    // minimized). Own shell window filtered out by pid.
    Q_INVOKABLE QString listWindows() const {
        const QString wmctrl = QStandardPaths::findExecutable(QStringLiteral("wmctrl"));
        if (wmctrl.isEmpty()) return QStringLiteral("[]");
        int rc = -1;
        const QString out = runCapture(wmctrl, {QStringLiteral("-l"),
                                                QStringLiteral("-p")}, rc, 4000);
        if (rc != 0) return QStringLiteral("[]");
        const QString xprop = QStandardPaths::findExecutable(QStringLiteral("xprop"));
        const qint64 selfPid = QCoreApplication::applicationPid();
        QJsonArray arr;
        const QStringList lines = out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            if (arr.size() >= 64) break;
            const QStringList tok = line.trimmed().split(QChar(' '), Qt::SkipEmptyParts);
            if (tok.size() < 5) continue;
            const QString id = tok.at(0);
            if (!validWinId(id)) continue;
            const int pid = tok.at(2).toInt();
            if (pid <= 0 || pid == selfPid) continue;
            const QString title = tok.mid(4).join(QStringLiteral(" ")).trimmed();
            if (title.isEmpty()) continue;
            {   // skip Plasma shell internal windows (desktop/panel bits)
                QFile comm(QStringLiteral("/proc/%1/comm").arg(pid));
                QString app0;
                if (comm.open(QIODevice::ReadOnly))
                    app0 = QString::fromUtf8(comm.readAll()).trimmed();
                if (app0 == QStringLiteral("plasmashell")) continue;
            }
            bool minimized = false;
            bool fullscreen = false;
            if (!xprop.isEmpty()) {
                int xrc = -1;
                const QString xo = runCapture(
                    xprop, {QStringLiteral("-id"), id,
                            QStringLiteral("_NET_WM_STATE")}, xrc, 1500);
                minimized = (xrc == 0 && xo.contains(QStringLiteral("HIDDEN")));
                fullscreen = (xrc == 0 && xo.contains(QStringLiteral("FULLSCREEN")));
            }
            QString app;
            QFile comm(QStringLiteral("/proc/%1/comm").arg(pid));
            if (comm.open(QIODevice::ReadOnly))
                app = QString::fromUtf8(comm.readAll()).trimmed();
            QJsonObject e;
            e.insert(QStringLiteral("id"), id);
            e.insert(QStringLiteral("desktop"), tok.at(1).toInt());
            e.insert(QStringLiteral("pid"), pid);
            e.insert(QStringLiteral("title"), title);
            e.insert(QStringLiteral("app"), app);
            e.insert(QStringLiteral("minimized"), minimized);
            e.insert(QStringLiteral("fullscreen"), fullscreen);
            arr.append(e);
        }
        return jsonCompact(QJsonDocument(arr));
    }

    Q_INVOKABLE bool activateWindow(const QString &id) const {
        if (!validWinId(id)) return false;
        const QString wmctrl = QStandardPaths::findExecutable(QStringLiteral("wmctrl"));
        if (wmctrl.isEmpty()) return false;
        int rc = -1;
        runCapture(wmctrl, {QStringLiteral("-i"), QStringLiteral("-r"), id,
                            QStringLiteral("-b"), QStringLiteral("remove,hidden")},
                   rc, 3000);
        rc = -1;
        runCapture(wmctrl, {QStringLiteral("-i"), QStringLiteral("-a"), id}, rc, 3000);
        return rc == 0;
    }

    Q_INVOKABLE bool minimizeWindow(const QString &id) const {
        if (!validWinId(id)) return false;
        const QString wmctrl = QStandardPaths::findExecutable(QStringLiteral("wmctrl"));
        if (wmctrl.isEmpty()) return false;
        int rc = -1;
        runCapture(wmctrl, {QStringLiteral("-i"), QStringLiteral("-r"), id,
                            QStringLiteral("-b"), QStringLiteral("add,hidden")},
                   rc, 3000);
        return rc == 0;
    }

    Q_INVOKABLE bool closeWindow(const QString &id) const {
        if (!validWinId(id)) return false;
        const QString wmctrl = QStandardPaths::findExecutable(QStringLiteral("wmctrl"));
        if (wmctrl.isEmpty()) return false;
        int rc = -1;
        runCapture(wmctrl, {QStringLiteral("-i"), QStringLiteral("-c"), id}, rc, 3000);
        return rc == 0;
    }

    // Phone frame (user feedback 2026-12-13): bottom-bar
    // "Pantalla completa" toggles the focused app window (Waydroid
    // weston toplevel) between framed and fullscreen.
    Q_INVOKABLE QString activeWindowId() const {
        const QString xprop = QStandardPaths::findExecutable(QStringLiteral("xprop"));
        if (xprop.isEmpty()) return QString();
        int rc = -1;
        const QString out = runCapture(
            xprop, {QStringLiteral("-root"), QStringLiteral("_NET_ACTIVE_WINDOW")},
            rc, 3000);
        if (rc != 0) return QString();
        const int hash = out.lastIndexOf(QLatin1Char('#'));
        if (hash < 0) return QString();
        const QString id = out.mid(hash + 1).trimmed();
        if (!validWinId(id)) return QString();
        // Canonical form matching wmctrl -l ids (zero-padded):
        // xprop prints 0x3000010, wmctrl 0x03000010 — strict string
        // compares in QML (runningWindowById) must see one form.
        const QString hex = id.mid(2).toLower();
        return QStringLiteral("0x") + hex.rightJustified(8, QLatin1Char('0'));
    }

    Q_INVOKABLE bool windowIsFullscreen(const QString &id) const {
        if (!validWinId(id)) return false;
        const QString xprop = QStandardPaths::findExecutable(QStringLiteral("xprop"));
        if (xprop.isEmpty()) return false;
        int rc = -1;
        const QString out = runCapture(
            xprop, {QStringLiteral("-id"), id, QStringLiteral("_NET_WM_STATE")},
            rc, 3000);
        return rc == 0 && out.contains(QStringLiteral("FULLSCREEN"));
    }

    // In-mode placement (user clarification 2026-12-13): in the
    // fullscreen desktop screens a launched program opens INSIDE
    // the mode frame — decorations off, inset in the content rect
    // between chrome top and bottom bar. For Waydroid (weston
    // toplevel) keep its phone size, centered in the content rect.
    Q_INVOKABLE bool placeWindowInMode(const QString &id, int x, int y,
                                       int w, int h, bool centerPhone) const {
        if (!validWinId(id)) return false;
        const QString wmctrl = QStandardPaths::findExecutable(QStringLiteral("wmctrl"));
        const QString xprop = QStandardPaths::findExecutable(QStringLiteral("xprop"));
        if (wmctrl.isEmpty()) return false;
        int rc = -1;
        runCapture(wmctrl, {QStringLiteral("-i"), QStringLiteral("-r"), id,
                            QStringLiteral("-b"), QStringLiteral("remove,fullscreen")},
                   rc, 3000);
        if (!xprop.isEmpty()) {
            runCapture(xprop,
                       {QStringLiteral("-id"), id, QStringLiteral("-f"),
                        QStringLiteral("_MOTIF_WM_HINTS"), QStringLiteral("32c"),
                        QStringLiteral("-set"), QStringLiteral("_MOTIF_WM_HINTS"),
                        QStringLiteral("0x2, 0x0, 0x0, 0x0, 0x0")},
                       rc, 3000);
        }
        int fx = x, fy = y, fw = w, fh = h;
        if (centerPhone) {
            const QString geo = runCapture(
                wmctrl, {QStringLiteral("-l"), QStringLiteral("-G")}, rc, 3000);
            const QStringList lines = geo.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
            for (const QString &line : lines) {
                const QStringList tok = line.trimmed().split(QChar(' '), Qt::SkipEmptyParts);
                if (tok.size() >= 6 && tok.at(0) == id) {
                    fw = qMin(tok.at(4).toInt(), w);
                    fh = qMin(tok.at(5).toInt(), h);
                    fx = x + (w - fw) / 2;
                    fy = y + (h - fh) / 2;
                    break;
                }
            }
        }
        rc = -1;
        runCapture(wmctrl,
                   {QStringLiteral("-i"), QStringLiteral("-r"), id,
                    QStringLiteral("-e"),
                    QStringLiteral("0,%1,%2,%3,%4").arg(fx).arg(fy).arg(fw).arg(fh)},
                   rc, 3000);
        if (rc != 0) return false;
        rc = -1;
        runCapture(wmctrl, {QStringLiteral("-i"), QStringLiteral("-a"), id}, rc, 3000);
        return rc == 0;
    }

    Q_INVOKABLE bool toggleWindowFullscreen(const QString &id) const {
        if (!validWinId(id)) return false;
        const QString wmctrl = QStandardPaths::findExecutable(QStringLiteral("wmctrl"));
        if (wmctrl.isEmpty()) return false;
        const bool was = windowIsFullscreen(id);
        int rc = -1;
        runCapture(wmctrl,
                   {QStringLiteral("-i"), QStringLiteral("-r"), id,
                    QStringLiteral("-b"),
                    was ? QStringLiteral("remove,fullscreen")
                        : QStringLiteral("add,fullscreen")},
                   rc, 3000);
        if (rc != 0) return was;
        return windowIsFullscreen(id);
    }

    // Capas absolutas (spec 2026-12-14, R3): la ventana SofIA nunca
    // queda en _NET_WM_STATE_BELOW al entrar a una capa (reproducido
    // en intento 12 tras pkill+sofia-tv-home: Plasma pelado visible
    // con la Shell escondida debajo).
    Q_INVOKABLE bool clearWindowBelow(const QString &id) const {
        if (!validWinId(id)) return false;
        const QString wmctrl = QStandardPaths::findExecutable(QStringLiteral("wmctrl"));
        if (wmctrl.isEmpty()) return false;
        int rc = -1;
        runCapture(wmctrl, {QStringLiteral("-i"), QStringLiteral("-r"), id,
                            QStringLiteral("-b"), QStringLiteral("remove,below")},
                   rc, 3000);
        runCapture(wmctrl, {QStringLiteral("-i"), QStringLiteral("-a"), id}, rc, 3000);
        return rc == 0;
    }

    Q_INVOKABLE bool raiseShellWindow() const {
        const QString wmctrl = QStandardPaths::findExecutable(QStringLiteral("wmctrl"));
        if (wmctrl.isEmpty()) return false;
        int rc = -1;
        const QString out = runCapture(wmctrl, {QStringLiteral("-l"), QStringLiteral("-G")}, rc, 3000);
        if (rc != 0) return false;
        const QString xprop = QStandardPaths::findExecutable(QStringLiteral("xprop"));
        if (xprop.isEmpty()) return false;
        // Root shell = largest window whose WM_CLASS is sofia-shell
        // (wmctrl token 6 is the client hostname — same for ALL
        // windows, including the Plasma desktop; filtering on it
        // activates the desktop instead. Verified 2026-12-14.)
        QString best; long bestArea = -1;
        const QStringList lines = out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            const QStringList tok = line.trimmed().split(QChar(' '), Qt::SkipEmptyParts);
            if (tok.size() < 7) continue;
            const QString cls = runCapture(xprop, {QStringLiteral("-id"), tok.at(0),
                                                   QStringLiteral("WM_CLASS")}, rc, 3000);
            if (!cls.contains(QStringLiteral("sofia-shell"))) continue;
            const long area = long(tok.at(4).toInt()) * long(tok.at(5).toInt());
            if (area > bestArea) { bestArea = area; best = tok.at(0); }
        }
        if (best.isEmpty()) return false;
        return clearWindowBelow(best);
    }

signals:
    void muteStateChanged();
    void wifiStateChanged();
    void fileSearchFinished(const QString &json);
    void iaContextChanged();
    void iaPresetChanged();
    void iaPageRequestedChanged();
    void perfTierChanged();
    void gioAvailableChanged();
    void tvHomeChanged();
    void tvHomeRequestedChanged();
    void homeModeChanged();
    void themeChanged();
    void welcomeSeenChanged();
    void requestedHomeModeChanged();
    void viewToastLabelChanged();
    void sofiaAiProposalFinished(const QString &json);

private:
    QString m_muteState = QStringLiteral("Sin datos");
    QString m_wifiState = QStringLiteral("Sin datos");
    bool m_muted = false;
    bool m_wifiOn = false;
    QProcess *m_searchProc = nullptr;
    QTimer *m_searchTimer = nullptr;
    int m_searchSeq = 0;
    int m_activeSeq = 0;
    QString m_iaContext;
    QString m_iaPreset;
    bool m_iaPageRequested = false;
    QString m_perfTier = QStringLiteral("balanced");
    bool m_gioAvailable = false;
    bool m_wmctrlAvailable = false;
    bool m_tvHome = false;
    bool m_tvHomeRequested = false;
    QString m_homeMode;  // "" = undecided (first run)
    QString m_theme = QStringLiteral("amanecer-sofia");
    bool m_welcomeSeen = false;
    QString m_requestedHomeMode;
    QString m_viewToastLabel;

    static QString shellPrefPath() {
        return homeClean() + QStringLiteral("/.config/sofia/shell.json");
    }

    static bool isHomeMode(const QString &m) {
        return m == QStringLiteral("tv") || m == QStringLiteral("fusion")
               || m == QStringLiteral("classic");
    }

    static bool isHexColor(const QString &s) {
        static const QRegularExpression re(
            QStringLiteral("^#[0-9A-Fa-f]{6}$"));
        return re.match(s).hasMatch();
    }

    static QJsonObject readPrefObject() {
        QFile f(shellPrefPath());
        if (!f.open(QIODevice::ReadOnly)) return QJsonObject();
        const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
        return doc.isObject() ? doc.object() : QJsonObject();
    }

    // Snapshot-then-write of the merged pref object (other keys,
    // including a legacy tvHome, are preserved untouched). Atomic:
    // write to a temp file in the same dir, fsync, rename over the
    // pref (no truncation window; a crash mid-write keeps the old
    // pref — verified failure class 2026-12-13, 0-byte shell.json).
    bool writePrefObject(const QJsonObject &o) {
        const QString path = shellPrefPath();
        QDir().mkpath(QFileInfo(path).absolutePath());
        QString snap;
        if (QFileInfo::exists(path)) {
            snap = path + QStringLiteral(".bak-")
                   + QString::number(
                         QDateTime::currentSecsSinceEpoch());
            QFile::copy(path, snap);
        }
        const QString tmpPath = path + QStringLiteral(".tmp");
        {
            QFile f(tmpPath);
            if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
                qWarning() << "sofia-pref: tmp open failed" << tmpPath;
                return false;
            }
            if (f.write(QJsonDocument(o).toJson(QJsonDocument::Compact)) < 0) {
                qWarning() << "sofia-pref: tmp write failed" << tmpPath;
                f.close();
                QFile::remove(tmpPath);
                return false;
            }
            f.flush();
            ::fsync(f.handle());
            f.close();
        }
        // QFile::rename over an existing file fails on this live
        // overlay (verified 2026-12-14: welcome prefs never landed
        // on a fresh home; manual mv works). Remove-then-rename,
        // restoring the snapshot if the rename still fails.
        if (QFileInfo::exists(path) && !QFile::remove(path)) {
            qWarning() << "sofia-pref: remove before rename failed" << path;
            QFile::remove(tmpPath);
            return false;
        }
        if (!QFile::rename(tmpPath, path)) {
            qWarning() << "sofia-pref: rename failed" << tmpPath << "->" << path;
            if (QFileInfo::exists(snap)) QFile::copy(snap, path);
            QFile::remove(tmpPath);
            return false;
        }
        return true;
    }

    void applyHomeMode(const QString &mode) {
        const bool tv = (mode == QStringLiteral("tv"));
        if (m_homeMode != mode) {
            m_homeMode = mode;
            emit homeModeChanged();
        }
        if (m_tvHome != tv) {
            m_tvHome = tv;
            emit tvHomeChanged();
        }
        // Capas absolutas: plasmashell runs ONLY in classic (the
        // modewatch enforces it too; toggling here makes mode
        // switches immediate instead of waiting for its poll).
        QProcess::startDetached(QStringLiteral("systemctl"),
            {QStringLiteral("--user"),
             mode == QStringLiteral("classic")
                 ? QStringLiteral("start") : QStringLiteral("stop"),
             QStringLiteral("plasma-plasmashell.service")});
    }

    // Pref load + SS5/SS12.1 migration (runs in the constructor):
    //   homeMode present            -> use it as-is
    //   legacy tvHome, no homeMode  -> tv/classic + theme default +
    //                                  synthetic welcomeSeen, persisted
    //                                  now (that user already decided
    //                                  with the old toggle: never nag)
    //   neither                     -> undecided (""), theme token
    //                                  default only; the welcome shows
    //                                  on first entry and writes prefs
    void loadHomePrefs() {
        const QJsonObject o = readPrefObject();
        const QString savedTheme = o.value(QStringLiteral("theme")).toString();
        if (isHexColor(savedTheme) || !savedTheme.isEmpty())
            m_theme = savedTheme.isEmpty()
                          ? QStringLiteral("amanecer-sofia")
                          : savedTheme;
        m_welcomeSeen = o.value(QStringLiteral("welcomeSeen")).toBool(false);
        const QString savedMode = o.value(QStringLiteral("homeMode")).toString();
        if (isHomeMode(savedMode)) {
            m_homeMode = savedMode;
            m_tvHome = (savedMode == QStringLiteral("tv"));
            return;
        }
        const QJsonValue legacy = o.value(QStringLiteral("tvHome"));
        if (legacy.isBool()) {
            const QString mode = legacy.toBool() ? QStringLiteral("tv")
                                                 : QStringLiteral("classic");
            QJsonObject merged = o;
            merged.insert(QStringLiteral("homeMode"), mode);
            if (merged.value(QStringLiteral("theme")).toString().isEmpty())
                merged.insert(QStringLiteral("theme"),
                              QStringLiteral("amanecer-sofia"));
            merged.insert(QStringLiteral("welcomeSeen"), true);
            writePrefObject(merged);
            m_homeMode = mode;
            m_tvHome = legacy.toBool();
            m_welcomeSeen = true;
            if (o.value(QStringLiteral("theme")).toString().isEmpty())
                m_theme = QStringLiteral("amanecer-sofia");
            qDebug() << "sofia-shell: migrated tvHome pref to homeMode"
                     << m_homeMode;
            return;
        }
        m_homeMode.clear();
        m_tvHome = false;
    }

    // Builtin first-class dirs, then user packs (user id wins over a
    // builtin with the same id, like XDG precedence in spirit).
    static QMap<QString, QString> collectThemeDirs() {
        QMap<QString, QString> byId;
        const QStringList roots = {
            QStringLiteral("/usr/share/sofia/themes"),
            QDir::homePath() + QStringLiteral("/.local/share/sofia/themes")};
        for (const QString &rootDir : roots) {
            const QFileInfoList dirs = QDir(rootDir).entryInfoList(
                QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
            for (const QFileInfo &di : dirs) {
                if (QFileInfo::exists(di.absoluteFilePath()
                                      + QStringLiteral("/manifest.json")))
                    byId.insert(di.fileName(), di.absoluteFilePath());
            }
        }
        return byId;
    }

    static bool readThemePack(const QString &dir, const QString &expectId,
                              QJsonObject *manifest, QString *outDir) {
        QFile f(dir + QStringLiteral("/manifest.json"));
        if (!f.open(QIODevice::ReadOnly)) return false;
        const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
        if (!doc.isObject()) return false;
        const QJsonObject m = doc.object();
        const QString id = m.value(QStringLiteral("id")).toString();
        if (id != expectId) return false;
        static const QRegularExpression slug(
            QStringLiteral("^[a-z0-9][a-z0-9-]*$"));
        if (!slug.match(id).hasMatch()) return false;
        for (const char *k : {"name_es", "author", "version"}) {
            if (m.value(QString::fromLatin1(k)).toString().trimmed().isEmpty())
                return false;
        }
        const QString shape = m.value(QStringLiteral("iconShape")).toString();
        if (shape != QStringLiteral("squircle")
            && shape != QStringLiteral("circle")
            && shape != QStringLiteral("square"))
            return false;
        const QString dock = m.value(QStringLiteral("dockStyle")).toString();
        if (dock != QStringLiteral("glass")
            && dock != QStringLiteral("solid")
            && dock != QStringLiteral("floating"))
            return false;
        const QJsonArray stops = m.value(QStringLiteral("shelfStops")).toArray();
        if (stops.size() != 3) return false;
        for (const QJsonValue &s : stops)
            if (!isHexColor(s.toString())) return false;
        const double wo = m.value(QStringLiteral("widgetOpacity")).toDouble(-1);
        if (wo < 0.0 || wo > 1.0) return false;
        const double rs = m.value(QStringLiteral("radiusScale")).toDouble(-1);
        if (rs < 0.8 || rs > 1.2) return false;
        const QJsonValue acc = m.value(QStringLiteral("accentSeed"));
        if (!acc.isNull() && !acc.isUndefined() && !isHexColor(acc.toString()))
            return false;
        const QJsonValue wp = m.value(QStringLiteral("wallpaper"));
        if (!wp.isNull() && !wp.isUndefined()) {
            const QString w = wp.toString();
            if (w.startsWith(QLatin1Char('/'))
                || w.split(QLatin1Char('/')).contains(QStringLiteral("..")))
                return false;
        }
        if (manifest) *manifest = m;
        if (outDir) *outDir = dir;
        return true;
    }

    bool themeExists(const QString &id) const {
        if (id.isEmpty()) return false;
        QMap<QString, QString> dirs = collectThemeDirs();
        if (!dirs.contains(id)) return false;
        QJsonObject m;
        return readThemePack(dirs.value(id), id, &m, nullptr);
    }

    static QJsonObject tokensForManifest(const QJsonObject &m,
                                         const QString &dir,
                                         const QString &id,
                                         bool useSavedAccent) {
        QJsonObject t;
        const QJsonArray stops = m.value(QStringLiteral("shelfStops")).toArray();
        QString accent = m.value(QStringLiteral("accentSeed")).toString();
        if (useSavedAccent) {
            const QString saved =
                readPrefObject().value(QStringLiteral("accent")).toString();
            if (isHexColor(saved)) accent = saved;
        }
        if (!isHexColor(accent) && stops.size() > 0)
            accent = stops.at(0).toString();
        if (!isHexColor(accent)) accent = QStringLiteral("#388CF8");
        const QString accent2 = stops.size() > 1
                                    ? stops.at(1).toString()
                                    : accent;
        QString shape = m.value(QStringLiteral("iconShape")).toString();
        QString dockStyle = m.value(QStringLiteral("dockStyle")).toString();
        double widgetOpacity = m.value(QStringLiteral("widgetOpacity")).toDouble(0.88);
        if (useSavedAccent) {
            // Personalizar overrides (saved pref wins over the pack):
            // iconShape radio + dock/barra style radio.
            const QJsonObject prefs = readPrefObject();
            const QString shapeOv = prefs.value(QStringLiteral("iconShape")).toString();
            if (shapeOv == QStringLiteral("squircle")
                || shapeOv == QStringLiteral("circle")
                || shapeOv == QStringLiteral("square"))
                shape = shapeOv;
            const QString dockOv = prefs.value(QStringLiteral("dockStyle")).toString();
            if (dockOv == QStringLiteral("glass") || dockOv == QStringLiteral("solid"))
                dockStyle = dockOv;
            else if (dockOv == QStringLiteral("transparent")) {
                dockStyle = QStringLiteral("glass");
                widgetOpacity = 0.35;
            }
        }
        const double rs = m.value(QStringLiteral("radiusScale")).toDouble(1.0);
        double factor = 0.27;
        if (shape == QStringLiteral("circle")) factor = 0.50;
        else if (shape == QStringLiteral("square")) factor = 0.14;
        QString wallpaper;
        const QString wp = m.value(QStringLiteral("wallpaper")).toString();
        if (!wp.isEmpty()
            && QFileInfo::exists(dir + QLatin1Char('/') + wp))
            wallpaper = dir + QLatin1Char('/') + wp;
        t.insert(QStringLiteral("id"), id);
        t.insert(QStringLiteral("name_es"),
                 m.value(QStringLiteral("name_es")).toString());
        t.insert(QStringLiteral("author"),
                 m.value(QStringLiteral("author")).toString());
        t.insert(QStringLiteral("version"),
                 m.value(QStringLiteral("version")).toString());
        t.insert(QStringLiteral("description_es"),
                 m.value(QStringLiteral("description_es")).toString());
        t.insert(QStringLiteral("accent"), accent);
        t.insert(QStringLiteral("accent2"), accent2);
        t.insert(QStringLiteral("accentSeed"),
                 m.value(QStringLiteral("accentSeed")).toString());
        t.insert(QStringLiteral("shelfStops"), stops);
        t.insert(QStringLiteral("iconShape"), shape);
        t.insert(QStringLiteral("iconRadiusFactor"), factor * rs);
        t.insert(QStringLiteral("iconTint"),
                 m.value(QStringLiteral("iconTint")).toString());
        t.insert(QStringLiteral("dockStyle"), dockStyle);
        t.insert(QStringLiteral("widgetOpacity"), widgetOpacity);
        t.insert(QStringLiteral("radiusScale"), rs);
        t.insert(QStringLiteral("fontScale"),
                 m.value(QStringLiteral("fontScale")).toDouble(1.0));
        t.insert(QStringLiteral("wallpaper"), wallpaper);
        t.insert(QStringLiteral("fallback"), false);
        return t;
    }

    QJsonObject tokensForId(const QString &id, bool useSavedAccent) const {
        QMap<QString, QString> dirs = collectThemeDirs();
        QJsonObject m;
        QString dir;
        if (dirs.contains(id) && readThemePack(dirs.value(id), id, &m, &dir))
            return tokensForManifest(m, dir, id, useSavedAccent);
        const QString def = QStringLiteral("amanecer-sofia");
        QJsonObject t;
        if (dirs.contains(def)
            && readThemePack(dirs.value(def), def, &m, &dir)) {
            t = tokensForManifest(m, dir, def, useSavedAccent);
        } else {
            // Last resort when no pack is readable (host probe): the
            // builtin brand tokens, so painting never breaks.
            t.insert(QStringLiteral("id"), def);
            t.insert(QStringLiteral("name_es"),
                     QStringLiteral("Amanecer SofIA"));
            t.insert(QStringLiteral("accent"), QStringLiteral("#388CF8"));
            t.insert(QStringLiteral("accent2"), QStringLiteral("#7A3FF2"));
            t.insert(QStringLiteral("shelfStops"),
                     QJsonArray{QStringLiteral("#388CF8"),
                                QStringLiteral("#7A3FF2"),
                                QStringLiteral("#FF5F9E")});
            t.insert(QStringLiteral("iconShape"),
                     QStringLiteral("squircle"));
            t.insert(QStringLiteral("iconRadiusFactor"), 0.27);
            t.insert(QStringLiteral("dockStyle"), QStringLiteral("glass"));
            t.insert(QStringLiteral("widgetOpacity"), 0.88);
            t.insert(QStringLiteral("radiusScale"), 1.0);
            t.insert(QStringLiteral("fontScale"), 1.0);
            t.insert(QStringLiteral("wallpaper"), QString());
        }
        t.insert(QStringLiteral("fallback"), true);
        return t;
    }

    static QString jsonCompact(const QJsonDocument &doc) {
        return QString::fromUtf8(doc.toJson(QJsonDocument::Compact));
    }

    static QString homeClean() {
        return QDir::cleanPath(QDir::homePath());
    }

    static bool underHome(const QString &cleaned) {
        if (cleaned.isEmpty()) return false;
        const QString h = homeClean();
        return cleaned == h || cleaned.startsWith(h + QLatin1Char('/'));
    }

    // Expand ~/..., absolute, or home-relative; clean; require
    // under $HOME. Returns empty when outside.
    static QString resolveUnderHome(const QString &raw) {
        QString r = raw.trimmed();
        if (r.isEmpty()) return QString();
        if (r == QStringLiteral("~"))
            r = homeClean();
        else if (r.startsWith(QStringLiteral("~/")))
            r = homeClean() + r.mid(1);
        else if (!r.startsWith(QLatin1Char('/')))
            r = homeClean() + QLatin1Char('/') + r;
        const QString cleaned = QDir::cleanPath(r);
        return underHome(cleaned) ? cleaned : QString();
    }

    static QString xdgDir(QStandardPaths::StandardLocation loc,
                          const QString &fallbackSub) {
        QString p = QStandardPaths::writableLocation(loc);
        if (p.isEmpty() || !underHome(QDir::cleanPath(p)))
            p = homeClean() + QLatin1Char('/') + fallbackSub;
        if (!QDir(p).exists()) {
            const QString alt = homeClean() + QLatin1Char('/') + fallbackSub;
            if (QDir(alt).exists()) p = alt;
        }
        return QDir::cleanPath(p);
    }

    static QString deskDirPath(const QString &key) {
        const QString k = key.trimmed().toLower();
        if (k == QStringLiteral("escritorio"))
            return homeClean() + QStringLiteral("/Escritorio");
        if (k == QStringLiteral("documentos")) {
            QString p = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
            if (p.isEmpty() || !underHome(QDir::cleanPath(p)))
                p = homeClean() + QStringLiteral("/Documentos");
            if (!QDir(p).exists()) {
                const QString alt = homeClean() + QStringLiteral("/Documentos");
                if (QDir(alt).exists()) p = alt;
            }
            return QDir::cleanPath(p);
        }
        if (k == QStringLiteral("descargas"))
            return xdgDir(QStandardPaths::DownloadLocation, QStringLiteral("Descargas"));
        if (k == QStringLiteral("imagenes")) {
            QString p = xdgDir(QStandardPaths::PicturesLocation, QStringLiteral("Imágenes"));
            return p;
        }
        if (k == QStringLiteral("musica"))
            return xdgDir(QStandardPaths::MusicLocation, QStringLiteral("Música"));
        if (k == QStringLiteral("videos"))
            return xdgDir(QStandardPaths::MoviesLocation, QStringLiteral("Videos"));
        return homeClean();
    }

    // Single path component, no traversal, no control chars.
    static QString sanitizeName(const QString &raw, const QString &fallback) {
        QString n = QFileInfo(raw.trimmed()).fileName().trimmed();
        QString out;
        for (const QChar &c : n) {
            if (c.unicode() >= 32 && c != QLatin1Char('\\'))
                out += c;
        }
        while (out.endsWith(QLatin1Char('.')) || out.endsWith(QLatin1Char(' ')))
            out.chop(1);
        if (out.size() > 80) out = out.left(80);
        if (out.isEmpty() || out == QStringLiteral(".") || out == QStringLiteral(".."))
            return fallback;
        return out;
    }

    static QString uniqueInDir(const QString &dir, const QString &base,
                               const QString &ext) {
        QString cand = dir + QLatin1Char('/') + base + ext;
        if (!QFileInfo::exists(cand)) return cand;
        int suf = 2;
        do {
            cand = dir + QLatin1Char('/') + base
                   + QStringLiteral("-%1").arg(suf++) + ext;
        } while (QFileInfo::exists(cand));
        return cand;
    }

    static bool validWinId(const QString &id) {
        static const QRegularExpression re(QStringLiteral("^0x[0-9a-fA-F]+$"));
        return re.match(id.trimmed()).hasMatch();
    }

    static QString typeStringFor(const QString &ext) {
        if (ext == QStringLiteral("txt") || ext == QStringLiteral("md"))
            return QStringLiteral("Documento de texto");
        if (ext == QStringLiteral("desktop"))
            return QStringLiteral("Acceso directo");
        if (ext == QStringLiteral("png") || ext == QStringLiteral("jpg") ||
            ext == QStringLiteral("jpeg") || ext == QStringLiteral("gif") ||
            ext == QStringLiteral("webp"))
            return QStringLiteral("Imagen");
        if (ext == QStringLiteral("mp3") || ext == QStringLiteral("wav") ||
            ext == QStringLiteral("flac") || ext == QStringLiteral("ogg"))
            return QStringLiteral("Audio");
        if (ext == QStringLiteral("mp4") || ext == QStringLiteral("mkv") ||
            ext == QStringLiteral("webm") || ext == QStringLiteral("avi"))
            return QStringLiteral("Video");
        if (ext == QStringLiteral("pdf"))
            return QStringLiteral("PDF");
        if (ext == QStringLiteral("exe") || ext == QStringLiteral("msi"))
            return QStringLiteral("Programa de Windows");
        if (ext.isEmpty()) return QStringLiteral("Archivo");
        return QStringLiteral("Archivo (%1)").arg(ext);
    }

    // Tier source (tvOS shell integration): SOFIA_PERF_TIER env
    // override (basic|balanced|high, Spanish aliases accepted),
    // else auto by RAM from /proc/meminfo: basic < 3 GiB,
    // balanced < 8 GiB, high otherwise. Spec SS2.1 bands are
    // 2 GB minimum (basic), 4-8 GB (balanced), 8 GB+ (high); the
    // 3 GiB threshold fills the 2-4 GB gap in the spec table.
    static QString detectPerfTier() {
        const QString env = qEnvironmentVariable("SOFIA_PERF_TIER")
                                .trimmed().toLower();
        if (env == QStringLiteral("basic") ||
            env == QStringLiteral("basica") ||
            env == QStringLiteral("básica"))
            return QStringLiteral("basic");
        if (env == QStringLiteral("balanced") ||
            env == QStringLiteral("equilibrada"))
            return QStringLiteral("balanced");
        if (env == QStringLiteral("high") ||
            env == QStringLiteral("alta"))
            return QStringLiteral("high");
        qint64 kb = -1;
        QFile f(QStringLiteral("/proc/meminfo"));
        if (f.open(QIODevice::ReadOnly)) {
            const QString all = QString::fromUtf8(f.readAll());
            static const QRegularExpression re(
                QStringLiteral("MemTotal:\\s*(\\d+)"));
            const QRegularExpressionMatch m = re.match(all);
            if (m.hasMatch()) kb = m.captured(1).toLongLong();
        }
        if (kb < 0) return QStringLiteral("balanced");
        if (kb < 3145728) return QStringLiteral("basic");
        if (kb < 8388608) return QStringLiteral("balanced");
        return QStringLiteral("high");
    }
    QProcess *m_aiProc = nullptr;
    QTimer *m_aiTimer = nullptr;
    QString m_aiContextDir;
    QString m_teachDir;

    QString writeSofiaTemp(const QString &name, const QString &content) const {
        const QString dir = QDir::homePath()
                            + QStringLiteral("/.local/share/sofia");
        QDir().mkpath(dir);
        const QString path = dir + QLatin1Char('/') + name;
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return QString();
        if (f.write(content.toUtf8()) < 0) return QString();
        return path;
    }

    void onAiFinished(QProcess *p) {
        const bool wasMine = (p == m_aiProc);
        if (wasMine) m_aiProc = nullptr;
        m_aiTimer->stop();
        const int rc = p->exitCode();
        QString out = stripAnsi(QString::fromUtf8(p->readAllStandardOutput()));
        const QString err = stripAnsi(QString::fromUtf8(p->readAllStandardError()));
        p->deleteLater();
        if (!wasMine) return;
        QJsonObject result;
        result.insert(QStringLiteral("ok"), false);
        // Find the JSON payload: fenced block first, then outermost {..}.
        QString jsonText;
        const int fence = out.indexOf(QStringLiteral("```"));
        if (fence >= 0) {
            const int start = out.indexOf(QLatin1Char('{'), fence);
            const int end = out.lastIndexOf(QLatin1Char('}'));
            if (start >= 0 && end > start) jsonText = out.mid(start, end - start + 1);
        }
        if (jsonText.isEmpty()) {
            const int start = out.indexOf(QLatin1Char('{'));
            const int end = out.lastIndexOf(QLatin1Char('}'));
            if (start >= 0 && end > start) jsonText = out.mid(start, end - start + 1);
        }
        QJsonDocument proposal = QJsonDocument::fromJson(jsonText.toUtf8());
        if (proposal.isNull()) {
            // Honest failure: no key / no network / timeout / non-JSON.
            // Timeout kill leaves rc=-1 with CrashExit; word it plainly.
            QString msg;
            if (rc != 0 && out.trimmed().isEmpty() && err.trimmed().isEmpty())
                msg = QStringLiteral("SofIA no respondio a tiempo (2 minutos) o sin conexion. "
                                     "Con clave/modelo configurado y red, reintenta; si no, queda "
                                     "la busqueda y el resumen local de la Shell.");
            else
                msg = QStringLiteral("El agente no devolvio una propuesta valida (rc=%1). "
                                     "Si falta la clave del modelo o la red, configuralos y reintenta.")
                        .arg(rc);
            result.insert(QStringLiteral("error"), msg);
            result.insert(QStringLiteral("exitCode"), rc);
            const QString raw = (out + err).trimmed().left(2000);
            result.insert(QStringLiteral("raw"), raw);
            emit sofiaAiProposalFinished(QString::fromUtf8(
                QJsonDocument(result).toJson(QJsonDocument::Compact)));
            return;
        }
        const QByteArray proposalBytes = proposal.toJson(QJsonDocument::Compact);
        const QString path = writeSofiaTemp(QStringLiteral("last-proposal.json"),
                                            QString::fromUtf8(proposalBytes));
        if (path.isEmpty()) {
            result.insert(QStringLiteral("error"),
                          QStringLiteral("No se pudo guardar la propuesta del agente."));
            emit sofiaAiProposalFinished(QString::fromUtf8(
                QJsonDocument(result).toJson(QJsonDocument::Compact)));
            return;
        }
        int vrc = -1;
        const QString vout = runCapture(
            QStringLiteral("python3"),
            {QStringLiteral("/usr/share/sofia/tools/sofia_ops.py"),
             QStringLiteral("validate"), path}, vrc, 60000);
        QJsonObject vobj;
        const QJsonDocument vdoc = QJsonDocument::fromJson(vout.toUtf8());
        if (vdoc.isObject()) vobj = vdoc.object();
        if (vobj.value(QStringLiteral("ok")).toBool()) {
            result.insert(QStringLiteral("ok"), true);
            result.insert(QStringLiteral("ops"),
                          vobj.value(QStringLiteral("ops")));
            result.insert(QStringLiteral("diffText"),
                          vobj.value(QStringLiteral("diff")).toString());
            result.insert(QStringLiteral("proposalPath"), path);
        } else {
            result.insert(QStringLiteral("error"),
                          QStringLiteral("La propuesta del agente no paso la validacion de seguridad. Nada fue aplicado."));
            result.insert(QStringLiteral("validationErrors"),
                          vobj.value(QStringLiteral("errors")));
            result.insert(QStringLiteral("raw"), out.trimmed().left(2000));
        }
        emit sofiaAiProposalFinished(QString::fromUtf8(
            QJsonDocument(result).toJson(QJsonDocument::Compact)));
    }

    void onSearchFinished(QProcess *p, int seq) {
        if (p == m_searchProc) m_searchProc = nullptr;
        if (seq == m_activeSeq) m_searchTimer->stop();
        QString out = QString::fromUtf8(p->readAllStandardOutput());
        p->deleteLater();
        if (seq != m_activeSeq) return;  // superseded by a newer search
        QJsonArray arr;
        const QStringList lines = out.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            if (arr.size() >= 12) break;
            QString path = line.trimmed();
            if (path.isEmpty()) continue;
            QJsonObject obj;
            obj.insert(QStringLiteral("name"), QFileInfo(path).fileName());
            obj.insert(QStringLiteral("path"), path);
            arr.append(obj);
        }
        emit fileSearchFinished(QString::fromUtf8(
            QJsonDocument(arr).toJson(QJsonDocument::Compact)));
    }

    static QString runCapture(const QString &program, const QStringList &args,
                              int &rc, int timeoutMs) {
        QProcess p;
        p.start(program, args);
        rc = -1;
        if (!p.waitForFinished(timeoutMs)) {
            // Task 6/7 fix: never leave a lingering pactl/nmcli behind.
            p.kill();
            p.waitForFinished(500);
            return QString();
        }
        rc = p.exitCode();
        return QString::fromUtf8(p.readAllStandardOutput()).trimmed();
    }

    void updateMute() {
        int rc = -1;
        QString out = runCapture(
            QStringLiteral("pactl"),
            {QStringLiteral("get-sink-mute"),
             QStringLiteral("@DEFAULT_SINK@")}, rc, 4000);
        // pactl localises under es_ES ("Mute: sí" / "Mute: no"); accept
        // both the English and Spanish spellings (guest-proven 2026-12-11).
        if (rc == 0 && (out.contains(QStringLiteral("yes")) ||
                        out.contains(QStringLiteral("sí")) ||
                        out.contains(QStringLiteral("si")))) {
            m_muted = true;
            m_muteState = QStringLiteral("Silenciado");
        } else if (rc == 0 && out.contains(QStringLiteral("no"))) {
            m_muted = false;
            m_muteState = QStringLiteral("Sonido activado");
        } else {
            m_muted = false;
            m_muteState = QStringLiteral("Sin datos");
        }
        emit muteStateChanged();
    }

    void updateWifi() {
        int rc = -1;
        QString out = runCapture(
            QStringLiteral("nmcli"),
            {QStringLiteral("radio"), QStringLiteral("wifi")}, rc, 4000);
        if (rc == 0 && out.contains(QStringLiteral("enabled"))) {
            m_wifiOn = true;
            m_wifiState = QStringLiteral("WiFi activada");
        } else if (rc == 0 && out.contains(QStringLiteral("disabled"))) {
            m_wifiOn = false;
            m_wifiState = QStringLiteral("WiFi desactivada");
        } else {
            m_wifiOn = false;
            m_wifiState = QStringLiteral("Sin datos");
        }
        emit wifiStateChanged();
    }
};

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("Sofia Shell"));
    app.setOrganizationName(QStringLiteral("Sofia"));

    // Icon theme: breeze ships with Plasma and inherits hicolor;
    // a plain Qt app would otherwise only see hicolor.
    if (QFile::exists(QStringLiteral("/usr/share/icons/breeze/index.theme")))
        QIcon::setThemeName(QStringLiteral("breeze"));

    Bridge bridge;
    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("icon"), new IconProvider());
    engine.rootContext()->setContextProperty(QStringLiteral("bridge"), &bridge);

    QString qmlPath = QStringLiteral("/usr/share/sofia/shell/main.qml");
    QString iaContextArg;
    QString iaPresetArg;
    bool iaPageArg = false;
    bool tvHomeArg = false;
    QString requestedModeArg;  // tv|fusion|classic, mirrors --*-home flags
    // Task 12 CLI: --ia-context=<path> | --ia-preset=<text> |
    // --ia-file=<path> (context=its dir, preset="Resume y sugiere
    // acciones para: <path>"). A bare non-option arg1 stays the QML
    // path (Sofia apps launch that way). Dolphin servicemenus pass
    // %f through these options, argv-safe (no shell involved).
    for (int i = 1; i < argc; ++i) {
        const QString a = QString::fromLocal8Bit(argv[i]);
        auto takeValue = [&i](const QString &arg, const QString &name) {
            if (arg.startsWith(name + QLatin1Char('=')))
                return arg.mid(name.length() + 1);
            return QString();
        };
        QString v;
        if (!(v = takeValue(a, QStringLiteral("--ia-context"))).isEmpty()) {
            iaContextArg = v;
        } else if (a == QStringLiteral("--ia-context") && i + 1 < argc) {
            iaContextArg = QString::fromLocal8Bit(argv[++i]);
        } else if (!(v = takeValue(a, QStringLiteral("--ia-preset"))).isEmpty()) {
            iaPresetArg = v;
        } else if (a == QStringLiteral("--ia-preset") && i + 1 < argc) {
            iaPresetArg = QString::fromLocal8Bit(argv[++i]);
        } else if (!(v = takeValue(a, QStringLiteral("--ia-file"))).isEmpty()) {
            iaContextArg = QFileInfo(v).absolutePath();
            iaPresetArg = QStringLiteral("Resume y sugiere acciones para: ") + v;
        } else if (a == QStringLiteral("--ia-file") && i + 1 < argc) {
            const QString f = QString::fromLocal8Bit(argv[++i]);
            iaContextArg = QFileInfo(f).absolutePath();
            iaPresetArg = QStringLiteral("Resume y sugiere acciones para: ") + f;
        } else if (a == QStringLiteral("--ia-page")) {
            iaPageArg = true;
        } else if (a == QStringLiteral("--tv-home")) {
            tvHomeArg = true;
            requestedModeArg = QStringLiteral("tv");
        } else if (a == QStringLiteral("--fusion-home")) {
            requestedModeArg = QStringLiteral("fusion");
        } else if (a == QStringLiteral("--classic-home")) {
            requestedModeArg = QStringLiteral("classic");
        } else if (!a.startsWith(QLatin1Char('-'))) {
            qmlPath = a;
        }
    }
    bridge.setIaContext(iaContextArg);
    bridge.setIaPreset(iaPresetArg);
    bridge.setIaPageRequested(iaPageArg);
    bridge.setTvHomeRequested(tvHomeArg);
    bridge.setRequestedHomeMode(requestedModeArg);
    // Autostart gating (SS5/SS12.5): an explicit mode flag wins over
    // the saved pref; "classic" never launches the shell; a flag that
    // contradicts a saved homeMode exits before any window (this is
    // the old --tv-home + tvHome=false exit, generalized). Undecided
    // prefs (first run) never exit here: the welcome decides.
    if (requestedModeArg == QStringLiteral("classic")) {
        qDebug() << "sofia-shell: --classic-home requested, exiting";
        return 0;
    }
    if (!requestedModeArg.isEmpty() && !bridge.homeMode().isEmpty()
        && requestedModeArg != bridge.homeMode()) {
        qDebug() << "sofia-shell: --" << requestedModeArg
                 << "-home but saved homeMode is" << bridge.homeMode()
                 << ", exiting";
        return 0;
    }
    engine.load(QUrl::fromLocalFile(qmlPath));
    if (engine.rootObjects().isEmpty()) {
        qWarning() << "sofia-shell: failed to load" << qmlPath;
        return 1;
    }
    return app.exec();
}

#include "main.moc"
