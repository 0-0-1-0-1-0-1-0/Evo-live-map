// livemap-quick: the Qt Quick front end. Same engine and same messages as the Tauri UI, in one process.

#include <QApplication>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlError>
#include <QQuickStyle>
#include <QJsonObject>
#include <QElapsedTimer>
#include <QTimer>
#include <QStringList>
#include <QFont>
#include <QUrl>
#include <QIcon>
#include <QPainter>
#include <QPixmap>
#include <QPolygonF>
#include <cstdio>
#include <cstdlib>

#include "core/coreserver.h"
#include "bridge.h"

QElapsedTimer t;          // referenced by the shared map code
static int g_qmlWarnings = 0;
static bool g_selftest = false;

static void messageHandler(QtMsgType type, const QMessageLogContext &context, const QString &msg)
{
    Q_UNUSED(context);
    static const QString romTag = "ECU identified: ROM ID ";
    if (msg.startsWith(romTag))
        CoreServer::setRomId(msg.mid(romTag.size()).trimmed());
    if (g_selftest)
        fprintf(stderr, "%s\n", qPrintable(msg));
    const QString level = type == QtDebugMsg ? "debug" : (type == QtInfoMsg ? "info" : "warn");
    CoreServer::send(QJsonObject{ { "type", "log" }, { "level", level }, { "text", msg } });
}

// Same logo as the web UI: a fuel-map grid, the engine's path through it, and the current cell.
static QIcon makeAppIcon()
{
    const QColor amber(245, 165, 36), teal(79, 209, 197), slate(28, 34, 43);
    QIcon icon;
    for (int s : { 16, 24, 32, 48, 64, 128, 256 })
    {
        QPixmap pm(s, s);
        pm.fill(Qt::transparent);
        QPainter p(&pm);
        p.setRenderHint(QPainter::Antialiasing);
        p.scale(s / 64.0, s / 64.0);
        p.setPen(QPen(amber, 3));
        p.setBrush(slate);
        p.drawRoundedRect(QRectF(4, 4, 56, 56), 14, 14);
        QColor cell = amber;
        cell.setAlphaF(0.35);
        p.setPen(Qt::NoPen);
        p.setBrush(cell);
        const QPointF cells[] = { { 14, 36 }, { 24, 36 }, { 34, 26 }, { 24, 26 }, { 44, 16 }, { 34, 16 } };
        for (const QPointF &c : cells)
            p.drawRoundedRect(QRectF(c, QSizeF(8, 8)), 1.5, 1.5);
        p.setPen(QPen(amber, 4, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        p.setBrush(Qt::NoBrush);
        p.drawPolyline(QPolygonF() << QPointF(12, 46) << QPointF(24, 38) << QPointF(34, 30) << QPointF(52, 16));
        p.setPen(Qt::NoPen);
        p.setBrush(teal);
        p.drawEllipse(QPointF(34, 30), 5, 5);
        p.end();
        icon.addPixmap(pm);
    }
    return icon;
}

int main(int argc, char *argv[])
{
    QCoreApplication::setAttribute(Qt::AA_EnableHighDpiScaling);
    QCoreApplication::setAttribute(Qt::AA_UseHighDpiPixmaps);
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);

    QApplication app(argc, argv);
    app.setOrganizationName("evo-live-map");
    app.setApplicationName("livemap-quick");
    app.setWindowIcon(makeAppIcon());
    QFont f("Segoe UI");
    f.setPixelSize(13);
    app.setFont(f);
    QQuickStyle::setStyle("Default");
    qRegisterMetaType<QVector<float>>("QVector<float>");

    // LIVEMAP_QUICK_SELFTEST=1: load the UI, print every QML warning, quit after 6 s (exit code 2 on warnings).
    g_selftest = qEnvironmentVariableIsSet("LIVEMAP_QUICK_SELFTEST");
    if (g_selftest)
        setvbuf(stderr, nullptr, _IONBF, 0);

    Bridge bridge;
    CoreServer::setSink([&bridge](const QByteArray &line) {
        const QString s = QString::fromUtf8(line).trimmed();
        if (g_selftest)
            fprintf(stderr, "core> %s\n", qPrintable(s.left(160)));
        QMetaObject::invokeMethod(&bridge, [&bridge, s]() { emit bridge.message(s); }, Qt::QueuedConnection);
    });
    qInstallMessageHandler(messageHandler);

    if (g_selftest) fprintf(stderr, "selftest: starting the engine\n");
    ecu *ECU = new ecu();
    commDevicesController ctrl(ECU);
    CoreServer server(ECU, &ctrl);
    QObject::connect(&bridge, &Bridge::toCore, &server, &CoreServer::handleLine, Qt::QueuedConnection);

    if (g_selftest) fprintf(stderr, "selftest: engine ready, loading QML\n");
    QQmlApplicationEngine engine;
    QObject::connect(&engine, &QQmlApplicationEngine::warnings, [](const QList<QQmlError> &ws) {
        for (const QQmlError &w : ws)
        {
            g_qmlWarnings++;
            fprintf(stderr, "QML: %s\n", qPrintable(w.toString()));
            fflush(stderr);
        }
    });
    engine.rootContext()->setContextProperty("core", &bridge);
    engine.rootContext()->setContextProperty("appDirUrl", QUrl::fromLocalFile(QCoreApplication::applicationDirPath()));
    engine.load(QUrl(QStringLiteral("qrc:/qml/Main.qml")));
    if (engine.rootObjects().isEmpty())
    {
        fprintf(stderr, "QML: Main.qml did not load\n");
        return 1;
    }
    if (g_selftest)
        fprintf(stderr, "selftest: QML loaded, running\n");
    if (g_selftest)
    {
        // Open every tab once so each page is laid out, then come back to the first one.
        QObject *root = engine.rootObjects().first();
        const QStringList tabs = { "live", "logger", "patcher", "about", "connect" };
        for (int i = 0; i < tabs.size(); ++i)
            QTimer::singleShot(800 * (i + 1), root, [root, tab = tabs[i]]() {
                fprintf(stderr, "selftest: tab %s\n", qPrintable(tab));
                root->setProperty("tab", tab);
            });
    }
    if (g_selftest)
        QTimer::singleShot(7000, &app, [&app]() {
            fprintf(stderr, "selftest: %d QML warning(s)\n", g_qmlWarnings);
            app.exit(g_qmlWarnings ? 2 : 0);
        });

    const int rc = app.exec();
    CoreServer::setSink(nullptr);
    fflush(stderr);
    _exit(rc);
}
