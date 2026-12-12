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
public:
    explicit Bridge(QObject *parent = nullptr) : QObject(parent) {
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

signals:
    void muteStateChanged();
    void wifiStateChanged();
    void fileSearchFinished(const QString &json);
    void iaContextChanged();
    void iaPresetChanged();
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
        } else if (!a.startsWith(QLatin1Char('-'))) {
            qmlPath = a;
        }
    }
    bridge.setIaContext(iaContextArg);
    bridge.setIaPreset(iaPresetArg);
    engine.load(QUrl::fromLocalFile(qmlPath));
    if (engine.rootObjects().isEmpty()) {
        qWarning() << "sofia-shell: failed to load" << qmlPath;
        return 1;
    }
    return app.exec();
}

#include "main.moc"
