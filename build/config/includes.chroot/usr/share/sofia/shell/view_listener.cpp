// sofia-view-listener: owns the global Ctrl+Alt+V shortcut via
// KGlobalAccel (Plasma 5.27, daemon org.kde.kglobalaccel) in every
// session mode — including the classic desktop where no Shell
// window is open. On activation it runs the cycle helper
// /usr/local/bin/sofia-view-cycle, which advances the saved
// homeMode (tv -> fusion -> classic -> tv), writes the pref
// atomically, and either signals the running Shell (its 1 s pref
// poll applies the change, apps keep running) or launches the
// Shell in the new mode. Single instance via an flock file.
#include <QGuiApplication>
#include <QAction>
#include <KGlobalAccel>
#include <QProcess>
#include <QTimer>
#include <cstdio>
#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <unistd.h>
#include <sys/file.h>

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    QCoreApplication::setApplicationName(QStringLiteral("sofia-view-listener"));
    QCoreApplication::setOrganizationName(QStringLiteral("SofIA"));

    // Single instance: exclusive lock on a runtime file.
    const QString runtimeDir = qEnvironmentVariable("XDG_RUNTIME_DIR", QStringLiteral("/tmp"));
    const QString lockPath = runtimeDir + QStringLiteral("/sofia-view-listener.lock");
    int lockFd = ::open(lockPath.toUtf8().constData(), O_CREAT | O_RDWR, 0600);
    if (lockFd >= 0) {
        if (::flock(lockFd, LOCK_EX | LOCK_NB) != 0) {
            std::fprintf(stderr, "sofia-view-listener: already running, exiting\n");
            return 0;
        }
        (void)::ftruncate(lockFd, 0);
        const QString pid = QString::number(::getpid()) + QLatin1Char('\n');
        (void)::write(lockFd, pid.toUtf8().constData(), pid.size());
    }

    QAction *cycleAction = new QAction(&app);
    cycleAction->setObjectName(QStringLiteral("CambiarVista"));
    cycleAction->setText(QStringLiteral("Cambiar vista"));
    QObject::connect(cycleAction, &QAction::triggered, []() {
        QProcess::startDetached(QStringLiteral("/usr/local/bin/sofia-view-cycle"),
                                QStringList{}, QString());
    });

    const QKeySequence shortcut(QStringLiteral("Ctrl+Alt+V"));
    auto tryRegister = [&]() -> bool {
        return KGlobalAccel::self()->setGlobalShortcut(cycleAction, shortcut);
    };
    bool registered = tryRegister();
    if (registered) {
        std::fprintf(stderr, "sofia-view-listener: Ctrl+Alt+V registered\n");
    } else {
        std::fprintf(stderr, "sofia-view-listener: global shortcut not registered yet, retrying\n");
    }
    // Keep re-asserting the registration: if the kglobalaccel daemon
    // restarts (session churn on mode switches), the shortcut would
    // otherwise be lost until this listener is restarted.
    QTimer *retry = new QTimer(&app);
    retry->setInterval(5000);
    QObject::connect(retry, &QTimer::timeout, [&app, &registered, tryRegister]() {
        const bool now = tryRegister();
        if (now && !registered)
            std::fprintf(stderr, "sofia-view-listener: Ctrl+Alt+V registered\n");
        registered = now;
    });
    retry->start();
    return app.exec();
}
