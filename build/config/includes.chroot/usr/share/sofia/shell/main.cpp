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
    // tvOS shell: perf tier for QML (basic|balanced|high).
    Q_PROPERTY(QString perfTier READ perfTier NOTIFY perfTierChanged)
    // Desktop-tab tools availability (gio trash / wmctrl windows).
    Q_PROPERTY(bool gioAvailable READ gioAvailable NOTIFY gioAvailableChanged)
    Q_PROPERTY(bool wmctrlAvailable READ wmctrlAvailable NOTIFY gioAvailableChanged)
    // Modo TV al iniciar: persistent pref (~/.config/sofia/shell.json,
    // default true) + --tv-home CLI request (autostart entry).
    Q_PROPERTY(bool tvHome READ tvHome NOTIFY tvHomeChanged)
    Q_PROPERTY(bool tvHomeRequested READ tvHomeRequested NOTIFY tvHomeRequestedChanged)
public:
    explicit Bridge(QObject *parent = nullptr) : QObject(parent) {
        m_tvHome = loadTvHomePref();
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
    void setTvHomeRequested(bool v) {
        if (m_tvHomeRequested == v) return;
        m_tvHomeRequested = v;
        emit tvHomeRequestedChanged();
    }

    // Persist {"tvHome": bool} to ~/.config/sofia/shell.json.
    Q_INVOKABLE bool setTvHomePref(bool v) {
        QJsonObject o;
        o.insert(QStringLiteral("tvHome"), v);
        const QString path = shellPrefPath();
        QDir().mkpath(QFileInfo(path).absolutePath());
        QFile f(path);
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return false;
        const bool ok = f.write(QJsonDocument(o).toJson(QJsonDocument::Compact)) >= 0;
        f.close();
        if (ok && m_tvHome != v) {
            m_tvHome = v;
            emit tvHomeChanged();
        }
        return ok;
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
            if (!xprop.isEmpty()) {
                int xrc = -1;
                const QString xo = runCapture(
                    xprop, {QStringLiteral("-id"), id,
                            QStringLiteral("_NET_WM_STATE")}, xrc, 1500);
                minimized = (xrc == 0 && xo.contains(QStringLiteral("HIDDEN")));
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

signals:
    void muteStateChanged();
    void wifiStateChanged();
    void fileSearchFinished(const QString &json);
    void iaContextChanged();
    void iaPresetChanged();
    void perfTierChanged();
    void gioAvailableChanged();
    void tvHomeChanged();
    void tvHomeRequestedChanged();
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
    QString m_perfTier = QStringLiteral("balanced");
    bool m_gioAvailable = false;
    bool m_wmctrlAvailable = false;
    bool m_tvHome = true;
    bool m_tvHomeRequested = false;

    static QString shellPrefPath() {
        return homeClean() + QStringLiteral("/.config/sofia/shell.json");
    }

    static bool loadTvHomePref() {
        QFile f(shellPrefPath());
        if (!f.open(QIODevice::ReadOnly)) return true;  // default: TV home on
        const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
        if (!doc.isObject()) return true;
        const QJsonValue v = doc.object().value(QStringLiteral("tvHome"));
        return v.isBool() ? v.toBool() : true;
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
    bool tvHomeArg = false;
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
        } else if (a == QStringLiteral("--tv-home")) {
            tvHomeArg = true;
        } else if (!a.startsWith(QLatin1Char('-'))) {
            qmlPath = a;
        }
    }
    bridge.setIaContext(iaContextArg);
    bridge.setIaPreset(iaPresetArg);
    bridge.setTvHomeRequested(tvHomeArg);
    if (tvHomeArg && !bridge.tvHome()) {
        qDebug() << "sofia-shell: --tv-home but pref tvHome=false, exiting";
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
