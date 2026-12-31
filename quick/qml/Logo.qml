// Shared control for the Qt Quick UI (kept in its own file: Qt 5.15.2 crashes on some inline components).
import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Canvas {
    implicitWidth: 28; implicitHeight: 28
    onPaint: {
        var g = getContext("2d"), s = width / 64
        g.reset(); g.scale(s, s)
        g.fillStyle = "#1C222B"; g.strokeStyle = "#F5A524"; g.lineWidth = 3
        g.beginPath(); g.roundedRect(4, 4, 56, 56, 14, 14); g.fill(); g.stroke()
        g.fillStyle = "rgba(245,165,36,0.35)"
        var cells = [[14, 36], [24, 36], [34, 26], [24, 26]]
        for (var i = 0; i < cells.length; i++) g.fillRect(cells[i][0], cells[i][1], 8, 8)
        g.strokeStyle = "#F5A524"; g.lineWidth = 4; g.lineCap = "round"; g.lineJoin = "round"
        g.beginPath(); g.moveTo(12, 46); g.lineTo(24, 38); g.lineTo(34, 30); g.lineTo(52, 16); g.stroke()
        g.fillStyle = "#4FD1C5"; g.beginPath(); g.arc(34, 30, 5, 0, Math.PI * 2); g.fill()
    }
}
