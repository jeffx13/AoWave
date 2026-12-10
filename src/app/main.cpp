#include <QQuickWindow>
#include <QtWebEngineQuick>
#include <QApplication>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QIcon>
#include <QFileInfo>
#include <QFile>
#include <QJsonDocument>
#include <QTranslator>
#include <QThreadPool>
#include <QTimer>
#include <QElapsedTimer>
#include <QtQml/qqmlextensionplugin.h>
#include <QtQml/qqmldebug.h>
#include "app/application.h"
#include "media/player/mpvplayer.h"
#include "media/render/videooutput.h"
#include "media/playlist/servers.h"
#include "system/platform.h"
#include "app/settings.h"
#include "app/logger.h"
#include "net/cloudflare.h"
#include "net/client.h"
#include <windows.h>

Q_IMPORT_QML_PLUGIN(AppPlugin)

extern "C" __declspec(dllexport) int aowaveMain(int argc, char *argv[]) {
    Log::mark("dll-entry");
    // dev\test.ps1 -Startup -QmlProfile runs one start under qmlprofiler
    if (qEnvironmentVariableIsSet("AOWAVE_QML_PROFILE")) QQmlDebuggingEnabler::enableDebugging(false);
    // first: a pool thread keeps its network manager for life, so an expiring one leaks it
    QThreadPool::globalInstance()->setExpiryTimeout(-1);
    CrashHandler::install();
    Platform::keepStateInAppFolder(Settings::tempDir());
    VideoOutput::loadShaderCompiler();
    QCoreApplication::setAttribute(Qt::AA_DisableShaderDiskCache);
    Log::forwardQtMessages();

    if (argc > 1 && qstrcmp(argv[1], "--warm-shaders") == 0) {
        QCoreApplication app(argc, argv);
        app.setApplicationName(QStringLiteral(APP_NAME "Warmup"));
        Log::openFile();
        const int code = ShaderCache::warm(QCoreApplication::arguments().mid(2));
        // its clips are local, so mpv ends in time; exiting under a shutdown still running could crash
        Mpv::waitForTerminations(std::chrono::seconds(10));
        return code;
    }

    if (const QByteArray flags = qgetenv("QTWEBENGINE_CHROMIUM_FLAGS"); !flags.contains("--log-level"))
        qputenv("QTWEBENGINE_CHROMIUM_FLAGS", (flags + " --log-level=1").trimmed());

    // before QGuiApplication, or the challenge page never commits a navigation
    QtWebEngineQuick::initialize();
    Log::mark("webengine");

    // alpha channel makes Qt use DirectComposition, so mpv's swapchain fits under
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Direct3D11);
    QQuickWindow::setDefaultAlphaBuffer(true);
    QApplication app(argc, argv);
    app.setApplicationName(QStringLiteral(APP_NAME));
    app.setApplicationVersion(QStringLiteral(APP_VERSION));
    app.setWindowIcon(QIcon(":/" MAIN_MODULE_URI "/resources/app.ico"));
    Log::mark("qapplication");

    // argv is ANSI and mangles Japanese file names
    const QStringList arguments = QCoreApplication::arguments();
    QString launchArgument = arguments.size() > 1 ? arguments.at(1) : QString();
    // the running copy has its own working directory
    if (const QFileInfo file(launchArgument); !launchArgument.isEmpty() && file.isRelative() && file.exists())
        launchArgument = file.absoluteFilePath();
    // never deleted, so the name stays held until the process ends, past settings' last save
    SingleInstance &instance = *new SingleInstance(QCoreApplication::applicationDirPath()
        + (Platform::quiet() ? QStringLiteral("|quiet|") + Settings::dataDir() : QString()));
    if (instance.handOff(launchArgument)) return 0;
    instance.listen();
    // before the other quit handlers, whose event loops would take a hand-off for a closing app
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &instance, &SingleInstance::close);
    QElapsedTimer quitting;
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &app, [&quitting] { quitting.start(); });
    Log::openFile();

    int exitCode = 0;
    qint64 handlersMs = 0;
    qint64 windowMs = 0;
    {
        // dates follow the app's language, English keeping Windows' formats; set before any worker thread,
        // as Qt requires, so a language switch reaches them on the next start
        const QString language = Settings::instance().uiLanguage();
        QLocale::setDefault(language == QLatin1String("en") ? QLocale::system() : QLocale(language));
        Application application(launchArgument);
        QTimer::singleShot(0, &application, &CrashHandler::reportPending);   // once main.qml listens for the toast
        application.setFont(":/" MAIN_MODULE_URI "/resources/app-font.ttf");
        Log::mark("font");

        QQmlApplicationEngine engine;
        // the window and its player go first, then the services the app was built on
        QObject::connect(&engine, &QObject::destroyed, &app, [&quitting, &windowMs] {
            windowMs = quitting.isValid() ? quitting.elapsed() : 0;
        });
        UiTranslator translator;
        const auto updateLanguage = [&]() {
            app.removeTranslator(&translator);
            translator.setLanguage(Settings::instance().uiLanguage());
            app.installTranslator(&translator);
            engine.retranslate();
        };
        QObject::connect(&Settings::instance(), &Settings::uiLanguageChanged, &engine, updateLanguage);
        updateLanguage();
        // an installed copy has App's qmldir only in its resources
        engine.addImportPath(QStringLiteral("qrc:/"));
        engine.addImportPath("qrc:/" MAIN_MODULE_URI "/src/ui");
        engine.setNetworkAccessManagerFactory(imageNetworkFactory());

        const QUrl url(QStringLiteral("qrc:/" MAIN_MODULE_URI "/src/ui/main.qml"));
        QObject::connect(&engine, &QQmlApplicationEngine::objectCreated,
                         &app, [&url](QObject *obj, const QUrl &objUrl) {
                             if (!obj && url == objUrl)
                                 QCoreApplication::exit(-1);
                         }, Qt::QueuedConnection);
        Log::mark("qml-load-begin");
        // the saved look first, or switching it after the build works out every colour and size again
        const Settings &settings = Settings::instance();
        if (QObject *theme = engine.singletonInstance<QObject *>(MAIN_MODULE_URI, "Theme")) {
            theme->setProperty("name", settings.themeName());
            theme->setProperty("reduceMotion", settings.reduceMotion());
            theme->setProperty("highContrast", settings.highContrast());
            theme->setProperty("customAccent", settings.accentColor());
        }
        if (QObject *ui = engine.singletonInstance<QObject *>(MAIN_MODULE_URI, "Ui"))
            ui->setProperty("uiScale", settings.uiScale());
        engine.load(url);
        Log::mark("qml-load-end");
        QWindow *window = engine.rootObjects().isEmpty()
                              ? nullptr : qobject_cast<QWindow *>(engine.rootObjects().first());
        if (window) application.attachWindow(window);
        QObject::connect(&instance, &SingleInstance::argumentReceived, &application,
                         [&application, window](const QString &argument) {
            if (!argument.isEmpty()) application.openArgument(argument);
            if (!window || Platform::quiet()) return;
            window->setWindowStates(window->windowStates() & ~Qt::WindowMinimized);
            window->show();
            window->raise();
            window->requestActivate();
        });
        exitCode = app.exec();
        Cloudflare::shutdown();
        handlersMs = quitting.isValid() ? quitting.elapsed() : 0;
    }
    const qint64 servicesMs = quitting.isValid() ? quitting.elapsed() : 0;

    // drain idle pools too, as Windows kills their threads at exit; past a second, a network call still
    // running or an mpv shutdown waiting out a DNS lookup ends with the process
    const QDeadlineTimer drain(1000);
    bool drained = Cloudflare::pageFetchPool().waitForDone(drain);
    drained = ServerSelector::probePool().waitForDone(drain) && drained;
    drained = DnsOverHttps::waitForLookups(drain) && drained;
    drained = QThreadPool::globalInstance()->waitForDone(drain) && drained;
    const bool playerGone = Mpv::waitForTerminations(std::chrono::milliseconds(drain.remainingTime()));
    // a launch made meanwhile waits for this copy to end, so a slow quit names its slow part here
    if (quitting.isValid()) {
        QString took = QStringLiteral("Quit took %1 ms: quit handlers %2 ms, window and player %3 ms, services %4 ms, "
                                      "worker pools %5 ms")
                           .arg(quitting.elapsed()).arg(handlersMs).arg(windowMs - handlersMs)
                           .arg(servicesMs - windowMs).arg(quitting.elapsed() - servicesMs);
        if (!drained) took += QStringLiteral("; a worker was still running");
        if (!playerGone) took += QStringLiteral("; mpv was still shutting down");
        logDebug() << "App" << took;
    }
    // Qt's own teardown also waits out its DNS lookups: settings are saved first, then it gets 3 s
    Settings::instance().syncFile();
    if (!drained || !playerGone) Platform::endProcess(exitCode);
    Platform::endProcessAfter(3000, exitCode);
    return exitCode;
}
