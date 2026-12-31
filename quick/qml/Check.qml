// Shared control for the Qt Quick UI (kept in its own file: Qt 5.15.2 crashes on some inline components).
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

CheckBox {
    id: ck
    font.pixelSize: 13
    indicator: Rectangle {
        implicitWidth: 16; implicitHeight: 16
        x: ck.leftPadding; y: (ck.height - height) / 2
        radius: 3
        color: ck.checked ? "#F5A524" : "#1C222B"
        border.color: ck.checked ? "#F5A524" : "#4A5568"
        Text { anchors.centerIn: parent; text: "✓"; visible: ck.checked; color: "#0E1116"; font.pixelSize: 12; font.bold: true }
    }
    contentItem: Text {
        leftPadding: ck.indicator.width + 8
        text: ck.text; color: "#E6E9EE"; font: ck.font
        verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
    }
}
