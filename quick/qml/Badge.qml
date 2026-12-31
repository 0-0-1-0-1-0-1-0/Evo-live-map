// Shared control for the Qt Quick UI (kept in its own file: Qt 5.15.2 crashes on some inline components).
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Rectangle {
    property string label: ""
    property string kind: ""
    radius: 11
    implicitWidth: bt.implicitWidth + 16; implicitHeight: 22
    color: kind === "ok" ? "#1F3A2C" : kind === "bad" ? "#3B1F1F" : "#1C222B"
    border.color: kind === "ok" ? "#2F855A" : kind === "bad" ? "#9B2C2C" : "#2F3846"
    Text { id: bt; anchors.centerIn: parent; text: parent.label; font.pixelSize: 12; color: parent.kind === "ok" ? "#9AE6B4" : parent.kind === "bad" ? "#FEB2B2" : "#C3CAD4" }
}
