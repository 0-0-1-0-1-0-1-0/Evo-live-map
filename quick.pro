# livemap-quick: the Qt Quick front end. Same sources as livemap.pro, the shared core,
# and a QML UI that mirrors the Tauri web UI.
include(livemap.pro)

TARGET = livemap-quick
QT += quick quickcontrols2 qml

SOURCES -= src/main.cpp
SOURCES += quick/quick_main.cpp \
    core/coreserver.cpp \
    core/patchset.cpp \
    core/evoscanlog.cpp \
    core/wideband.cpp
HEADERS += quick/bridge.h \
    core/coreserver.h \
    core/patchset.h \
    core/evoscanlog.h \
    core/wideband.h \
    core/wbparsers.h
RESOURCES += quick/qml.qrc
