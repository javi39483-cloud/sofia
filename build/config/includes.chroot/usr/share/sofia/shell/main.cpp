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
public:
    explicit Bridge(QObject *parent = nullptr) : QObject(parent) {
        m_searchTimer = new QTimer(this);
        m_searchTimer->setSingleShot(true);
        connect(m_searchTimer, &QTimer::timeout, this, [this]() {
            // Timeout: kill the running find; its finished handler then
            // emits whatever partial output was collected (bounded).
            if (m_searchProc) m_searchProc->kill();
        });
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

private:
    QString m_muteState = QStringLiteral("Sin datos");
    QString m_wifiState = QStringLiteral("Sin datos");
    bool m_muted = false;
    bool m_wifiOn = false;
    QProcess *m_searchProc = nullptr;
    QTimer *m_searchTimer = nullptr;
    int m_searchSeq = 0;
    int m_activeSeq = 0;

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
    if (argc > 1) qmlPath = QString::fromLocal8Bit(argv[1]);
    engine.load(QUrl::fromLocalFile(qmlPath));
    if (engine.rootObjects().isEmpty()) {
        qWarning() << "sofia-shell: failed to load" << qmlPath;
        return 1;
    }
    return app.exec();
}

#include "main.moc"
