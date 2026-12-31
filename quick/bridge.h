#ifndef BRIDGE_H
#define BRIDGE_H

// The Qt Quick UI talks to the same CoreServer as the Tauri UI, with the same JSON messages,
// but in-process: QML calls send(), and the core's events arrive as message() signals.

#include <QObject>
#include <QString>
#include <QJsonObject>

#include "core/coreserver.h"

class Bridge : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;

    Q_INVOKABLE void send(const QString &line) { emit toCore(line); }
    Q_INVOKABLE void start()
    {
        CoreServer::send(QJsonObject{ { "type", "ready" }, { "version", QString(GIT_VERSION) } });
    }

signals:
    void message(const QString &line);   // core -> QML
    void toCore(const QString &line);    // QML -> core
};

#endif // BRIDGE_H
