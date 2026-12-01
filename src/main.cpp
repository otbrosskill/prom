// prom — a fast, keyboard-first file manager.

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusInterface>
#include <QFont>
#include <QGuiApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QUrl>
#include <cstdio>

#include "backend.h"
#include "filemanager1.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[])
{
    QStringList startPaths;
    bool newWindow = false;
    bool select = false;
    for (int i = 1; i < argc; ++i) {
        const QString argument = QString::fromLocal8Bit(argv[i]);
        if (argument == "--version" || argument == "-v") {
            std::printf("prom 0.4.0\n");
            return 0;
        }
        if (argument == "--help" || argument == "-h") {
            std::printf("prom — a fast, keyboard-first file manager.\n\n"
                        "Usage: prom [options] [path...]\n\n"
                        "  --select PATH   open PATH's folder and select it\n"
                        "  --new-window    always open a new window\n"
                        "  --version       print the version\n"
                        "  --help          show this help\n\n"
                        "A folder opens as-is; a file opens its parent folder and\n"
                        "selects the file. Without a path prom starts in $HOME.\n"
                        "Several files open their folder with all of them selected.\n");
            return 0;
        }
        if (argument == "--new-window") {
            newWindow = true;
            continue;
        }
        if (argument == "--select") {
            select = true;
            continue;
        }
        if (argument == "--")
            continue;
        if (argument.startsWith('-') && argument != "-")
            continue;
        const QUrl url(argument);
        startPaths.append(url.isLocalFile() ? url.toLocalFile() : argument);
    }
    const QString startPath = startPaths.value(0);

    QGuiApplication app(argc, argv);
    app.setApplicationName("prom");
    app.setApplicationVersion("0.4.0");

    // One prom owns the instance name. A second launch hands its path to the
    // running window and exits; --new-window skips this on purpose.
    const bool haveSessionBus = QDBusConnection::sessionBus().isConnected();
    if (haveSessionBus && !newWindow) {
        const QDBusConnection bus = QDBusConnection::sessionBus();
        if (bus.interface()->isServiceRegistered("org.prom.Instance").value()) {
            QDBusInterface existing("org.prom.Instance", "/org/prom/Instance",
                                    "org.prom.Instance", bus);
            existing.call("Open", startPaths, select);
            return 0;
        }
    }

    // Matches the window to prom.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon.
    app.setDesktopFileName("prom");
    // The icon lives inside the binary as well, so prom keeps its face when
    // run from a build folder or downloaded without a package.
    QIcon icon;
    for (const auto *size : {"16", "24", "32", "48", "64", "128", "256", "512"})
        icon.addFile(QStringLiteral(":/icons/prom-%1.png").arg(QString::fromLatin1(size)));
    if (icon.availableSizes().isEmpty())
        icon = QIcon::fromTheme("prom");
    app.setWindowIcon(icon);

    QQuickStyle::setStyle("Material");

    // Omarchy ships Departure Mono; the fallback keeps prom readable anywhere.
    QFont font(QStringLiteral("Departure Mono"));
    font.setStyleHint(QFont::Monospace);
    font.setPixelSize(12);
    app.setFont(font);

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the Omarchy language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend backend(startPath);
    QObject::connect(&translator, &Translator::changed, &backend, &Backend::retranslate);

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;
    if (startPaths.size() > 1) {
        backend.goTo(startPaths.first());
        backend.selectPaths(startPaths);
    }

    if (!haveSessionBus || newWindow)
        return app.exec();

    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    PromInstance instance;
    instance.setBackend(&backend);
    instance.setWindow(window);
    if (!instance.registerService()) {
        // Someone claimed the name between the check above and now; hand the
        // path over instead of starting a second window.
        const QDBusConnection bus = QDBusConnection::sessionBus();
        QDBusInterface existing("org.prom.Instance", "/org/prom/Instance",
                                "org.prom.Instance", bus);
        existing.call("Open", startPaths, select);
        return 0;
    }

    // Best effort: another file manager may already own the standard name.
    FileManager1 fileManager;
    fileManager.setBackend(&backend);
    fileManager.setWindow(window);
    fileManager.registerService();

    return app.exec();
}
