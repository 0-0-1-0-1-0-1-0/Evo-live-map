// Shared control for the Qt Quick UI (kept in its own file: Qt 5.15.2 crashes on some inline components).
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Button {
    id: b
    property string kind: ""
    hoverEnabled: true
    font.pixelSize: 13
    font.bold: kind !== ""
    leftPadding: 14; rightPadding: 14; topPadding: 0; bottomPadding: 0
    implicitHeight: 34
    contentItem: Text {
        text: b.text; font: b.font; elide: Text.ElideRight
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        color: b.kind === "go" ? "#E6FFFA" : b.kind === "stop" ? "#9AE6B4" : b.kind === "warn" ? "#F5A524" : "#E6E9EE"
        opacity: b.enabled ? 1 : 0.5
    }
    background: Rectangle {
        radius: 8
        color: b.kind === "go" ? (b.hovered && b.enabled ? "#276749" : "#22543D") : b.kind === "stop" ? "#1F3A2C" : b.kind === "warn" ? "#3A2A10" : (b.down ? "#262D38" : "#1C222B")
        border.width: 1
        border.color: b.hovered && b.enabled ? "#F5A524" : (b.kind === "go" || b.kind === "stop") ? "#2F855A" : b.kind === "warn" ? "#B7791F" : "#2F3846"
        opacity: b.enabled ? 1 : 0.5
    }
}
