// Shared control for the Qt Quick UI (kept in its own file: Qt 5.15.2 crashes on some inline components).
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

ComboBox {
    id: cb
    implicitHeight: 38
    font.pixelSize: 13
    contentItem: Text {
        leftPadding: 10; rightPadding: 30
        text: cb.displayText; font: cb.font; color: "#E6E9EE"
        verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
        opacity: cb.enabled ? 1 : 0.6
    }
    background: Rectangle { radius: 8; color: "#1C222B"; border.color: cb.activeFocus || cb.hovered ? "#F5A524" : "#2F3846"; opacity: cb.enabled ? 1 : 0.6 }
    indicator: Text { x: cb.width - width - 12; y: (cb.height - height) / 2; text: "▾"; color: "#9AA4B2"; font.pixelSize: 14 }
    delegate: ItemDelegate {
        width: cb.width
        highlighted: cb.highlightedIndex === index
        contentItem: Text {
            text: cb.textRole ? modelData[cb.textRole] : modelData
            color: highlighted ? "#F5A524" : "#E6E9EE"; font: cb.font
            elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle { color: highlighted ? "#3A2A10" : "#1C222B" }
    }
    popup.background: Rectangle { color: "#1C222B"; border.color: "#2F3846"; radius: 6 }
}
