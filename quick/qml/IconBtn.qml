// Shared control for the Qt Quick UI (kept in its own file: Qt 5.15.2 crashes on some inline components).
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Button {
    id: ib
    property string glyph: ""
    hoverEnabled: true
    implicitWidth: 30; implicitHeight: 30
    padding: 0
    contentItem: Text { text: ib.glyph; color: "#C3CAD4"; font.pixelSize: 13; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
    background: Rectangle { radius: 6; color: "#1C222B"; border.color: ib.hovered ? "#F5A524" : "#262D38" }
}
