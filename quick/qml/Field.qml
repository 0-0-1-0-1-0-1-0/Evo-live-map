// Shared control for the Qt Quick UI (kept in its own file: Qt 5.15.2 crashes on some inline components).
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

TextField {
    id: tf
    implicitHeight: 38
    color: "#E6E9EE"
    font.pixelSize: 13
    selectByMouse: true
    leftPadding: 10
    background: Rectangle { radius: 8; color: "#1C222B"; border.color: tf.activeFocus ? "#F5A524" : "#2F3846" }
}
