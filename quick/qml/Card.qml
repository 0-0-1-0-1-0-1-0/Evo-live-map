// Shared control for the Qt Quick UI (kept in its own file: Qt 5.15.2 crashes on some inline components).
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Rectangle {
    default property alias content: col.data
    color: "#151A21"; radius: 10; border.color: "#262D38"
    implicitHeight: col.implicitHeight + 32
    ColumnLayout { id: col; anchors.fill: parent; anchors.margins: 16; spacing: 12 }
}
