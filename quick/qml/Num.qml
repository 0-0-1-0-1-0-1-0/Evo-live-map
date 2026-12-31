// Shared control for the Qt Quick UI (kept in its own file: Qt 5.15.2 crashes on some inline components).
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Rectangle {
    property string n: "1"
    width: 24; height: 24; radius: 12; color: "#3A2A10"
    Text { anchors.centerIn: parent; text: parent.n; color: "#F5A524"; font.bold: true; font.pixelSize: 13 }
}
