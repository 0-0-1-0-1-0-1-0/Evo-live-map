import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15
import QtQuick.Dialogs 1.3
import Qt.labs.settings 1.0

// Evo Live Map - Qt Quick front end.
// Mirrors the Tauri web UI (app/ui) screen for screen and sends the same JSON messages to the core.

ApplicationWindow {
    id: app
    width: 1400
    height: 880
    minimumWidth: 1000
    minimumHeight: 640
    visible: true
    title: "Evo Live Map"
    color: th.bg

    readonly property var th: ({
        bg: "#0E1116", panel: "#151A21", panel2: "#1C222B", side: "#12161C", card: "#1A1F27",
        line: "#262D38", line2: "#2F3846", text: "#E6E9EE", soft: "#C3CAD4", dim: "#9AA4B2", faint: "#7A8494",
        amber: "#F5A524", amberBg: "#3A2A10", teal: "#4FD1C5", green: "#9AE6B4", red: "#FEB2B2",
        mono: "Consolas"
    })

    // ------------------------------------------------------------------ state
    Settings {
        id: settings
        category: "ui"
        property string tab: "connect"
        property string deviceId: ""
        property int modelId: 0
        property int protoId: -1
        property string openMaps: "[]"
        property string layout: "auto"
        property bool showTech: false
        property string wbSource: "ecu"
        property string wbPreset: "aem1"
        property real wbA0: 10
        property real wbA5: 20
        property string chartSel: "[]"
    }

    property string tab: "connect"
    property bool coreAlive: false
    property string version: ""
    property var devices: []
    property int deviceIndex: -1
    property var models: []
    property var protos: []
    property bool connected: false
    property bool connecting: false
    property bool failed: false
    property string romId: ""
    property var maps: []
    property var mut: ({})
    property var live: []
    property int liveTick: 0
    property var edited: ({})
    property int editTick: 0
    property var openMaps: []
    property int openTick: 0
    property var popWins: ({})
    property int poppedTick: 0
    property bool resetArmed: false
    property var logger: ({ recording: false, path: "", rows: 0, seconds: 0 })
    property var chartSel: []
    property var hist: []
    property var patcher: ({ xml: "", rom: "", romSize: 0, dirty: false, patches: [] })
    property string patchSel: ""
    property string forceArm: ""
    property bool overwriteArm: false

    readonly property var wbPresets: [
        { id: "aem1", label: "AEM 30-2300 gen 1 (0–5 V = 10–20 AFR)", a0: 10, a5: 20 },
        { id: "aemx", label: "AEM X-Series 30-0300 (0–5 V = 8.5–18 AFR)", a0: 8.5, a5: 18 },
        { id: "inno", label: "Innovate LC-1 / LC-2 default (0–5 V = 7.35–22.39 AFR)", a0: 7.35, a5: 22.39 },
        { id: "custom", label: "Custom (PLX or a reprogrammed controller)" }
    ]
    readonly property var layouts: [["auto", "Auto", "Fit all ticked maps"], ["1", "1", "Single map"], ["2h", "1|1", "Two side by side"], ["2v", "1/1", "Two stacked"], ["4", "2×2", "Four-way split"]]
    readonly property var tabs: [["connect", "Connect & Setup"], ["live", "Live Map"], ["logger", "Logger"], ["patcher", "Patcher"], ["about", "About"]]
    readonly property var pstatus: ({ patched: ["Patched", "ok"], original: ["Not patched", ""], mismatch: ["Matches neither", "bad"], outside: ["Outside this ROM", "bad"], noRom: ["Open a ROM", ""] })

    ListModel { id: logModel }
    Timer { id: resetTimer; interval: 3000; onTriggered: app.resetArmed = false }
    Timer { id: forceTimer; interval: 3000; onTriggered: app.forceArm = "" }
    Timer { id: overwriteTimer; interval: 3000; onTriggered: app.overwriteArm = false }

    // ------------------------------------------------------------------ helpers
    function send(o) { core.send(JSON.stringify(o)) }
    function esc(s) { return String(s === undefined || s === null ? "" : s).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function decimals(f) { var m = /%[-+ #0]*\d*\.(\d+)[fg]/.exec(f || ""); return m ? Number(m[1]) : 0 }
    function fmt(v, f) { return Number(v).toFixed(decimals(f)) }
    function fmtLive(v) { var a = Math.abs(v); return Number(v).toFixed(a >= 100 ? 0 : a >= 10 ? 1 : 2) }
    function nearest(arr, v) { var b = 0, bd = Infinity; for (var i = 0; i < arr.length; i++) { var d = Math.abs(arr[i] - v); if (d < bd) { bd = d; b = i } } return b }
    function shortName(n) { n = String(n || ""); return n.length > 9 ? n.slice(0, 9) : n }
    function prep(m) { var lo = Infinity, hi = -Infinity; for (var i = 0; i < m.cells.length; i++) { var v = m.cells[i]; if (v < lo) lo = v; if (v > hi) hi = v } m._lo = lo; m._hi = hi }
    function cellBg(m, v) { var t = m._hi > m._lo ? Math.max(0, Math.min(1, (v - m._lo) / (m._hi - m._lo))) : 0.5; return Qt.hsla((210 - t * 195) / 360, 0.55, 0.30, 1) }
    function isEdited(mi, k) { var s = edited[mi]; return s ? s[k] === true : false }
    function editedCount() { var n = 0; for (var k in edited) n += Object.keys(edited[k]).length; return n }
    function addLog(level, msg) {
        logModel.append({ t: Qt.formatTime(new Date(), "hh:mm:ss"), level: String(level), msg: String(msg) })
        if (logModel.count > 3000) logModel.remove(0, logModel.count - 3000)
    }
    function setTab(t) { tab = t; settings.tab = t }
    function currentDevice() { return deviceIndex >= 0 && deviceIndex < devices.length ? devices[deviceIndex] : null }
    function statusInfo() {
        if (!coreAlive) return { dot: th.dim, text: "Starting the engine…" }
        if (connecting) return { dot: th.amber, text: "Connecting…" }
        if (connected) return { dot: "#48BB78", text: "Connected · " + (currentDevice() ? currentDevice().label : "adapter") + " · ROM " + (romId || "?") }
        if (failed) return { dot: "#F56565", text: "Connection failed · see the log" }
        if (!devices.length) return { dot: th.dim, text: "No adapter found · plug in the cable" }
        return { dot: th.dim, text: "Not connected · adapter ready" }
    }
    function canConnect() { return connected || (coreAlive && !connecting && deviceIndex >= 0 && protoIdValid()) }
    function protoIdValid() { return settings.protoId >= 0 && protos.some(function (p) { return p.id === settings.protoId }) }
    function connectLabel() { return connected ? "Disconnect ECU" : (connecting ? "Connecting…" : "Connect ECU") }
    function toggleConnect() {
        if (connected) { send({ cmd: "disconnect" }); addLog("info", "Disconnecting…"); return }
        connecting = true; failed = false
        send({ cmd: "connect" })
    }
    function resetRam() {
        if (!resetArmed) { resetArmed = true; resetTimer.restart(); return }
        resetArmed = false; resetTimer.stop()
        send({ cmd: "resetRam" })
    }
    function selectDevice(i) {
        if (i < 0 || i >= devices.length) return
        deviceIndex = i; settings.deviceId = devices[i].id
        send({ cmd: "selectDevice", index: i })
    }
    function wbIndex() {
        if (settings.wbSource !== "ecu") return -1
        for (var n in mut) if (/o2\s*sensor\s*2|wide\s*band|wbo2/i.test(mut[n])) return Number(n)
        return -1
    }
    function wbRange() {
        for (var i = 0; i < wbPresets.length; i++) if (wbPresets[i].id === settings.wbPreset && wbPresets[i].a0 !== undefined) return [wbPresets[i].a0, wbPresets[i].a5]
        return [settings.wbA0, settings.wbA5]
    }
    function afrText() {
        var wi = wbIndex(); if (wi < 0 || wi >= live.length) return "--"
        var r = wbRange(), volts = Math.max(0, Math.min(5, live[wi]))
        return (r[0] + (r[1] - r[0]) * volts / 5).toFixed(1)
    }
    function mutList() { var a = []; for (var n in mut) a.push({ n: Number(n), name: mut[n] }); a.sort(function (x, y) { return x.n - y.n }); return a }

    // live map
    function isOpen(name) { return openMaps.indexOf(name) >= 0 }
    function setOpen(name, on) {
        var a = openMaps.filter(function (n) { return n !== name })
        if (on) a.push(name)
        openMaps = a; settings.openMaps = JSON.stringify(a); openTick++
    }
    function visibleMaps() {
        var idx = []
        for (var i = 0; i < openMaps.length; i++) {
            var mi = -1
            for (var j = 0; j < maps.length; j++) if (maps[j].name === openMaps[i]) { mi = j; break }
            if (mi >= 0 && !popWins[mi]) idx.push(mi)
        }
        var lim = ({ "1": 1, "2h": 2, "2v": 2, "4": 4 })[settings.layout]
        return lim ? idx.slice(0, lim) : idx
    }
    function gridCols(n) {
        if (settings.layout === "1" || settings.layout === "2v") return 1
        if (settings.layout === "2h" || settings.layout === "4") return Math.max(1, Math.min(2, n))
        return Math.max(1, Math.ceil(Math.sqrt(n)))
    }
    function mapCats() {
        var cats = [], byName = {}
        for (var i = 0; i < maps.length; i++) {
            var c = maps[i].category || "Other"
            if (byName[c] === undefined) { byName[c] = cats.length; cats.push({ name: c, ids: [] }) }
            cats[byName[c]].ids.push(i)
        }
        return cats
    }
    function popOut(i) {
        if (popWins[i]) { popWins[i].raise(); popWins[i].requestActivate(); return }
        var w = popoutComp.createObject(null, { mapIndex: i })
        var p = popWins; p[i] = w; popWins = p; poppedTick++
    }
    function dock(i) {
        var p = popWins; var w = p[i]; delete p[i]; popWins = p; poppedTick++
        if (w) Qt.callLater(function () { w.destroy() })
    }
    function writeCell(mi, r, c, v) {
        var m = maps[mi]; if (!m) return
        if (m.max > m.min && (v < m.min || v > m.max)) { addLog("warn", v + " is outside the range for " + m.name + " (" + m.min + " to " + m.max + "). Not written."); return }
        send({ cmd: "writeCell", map: mi, row: r, col: c, value: v })
    }

    // logger
    function pushHistory(v) {
        var now = Date.now() / 1000
        hist.push({ t: now, v: v })
        while (hist.length && now - hist[0].t > 120) hist.shift()
    }
    function fmtDur(s) { s = Math.floor(s || 0); var m = Math.floor(s / 60); var r = s % 60; return m + ":" + (r < 10 ? "0" : "") + r }
    function setChart(n, on) {
        var a = chartSel.filter(function (x) { return x !== n })
        if (on) a.push(n)
        chartSel = a; settings.chartSel = JSON.stringify(a)
    }
    function chartChannels() { var l = mutList(); return chartSel.filter(function (n) { return l.some(function (c) { return c.n === n }) }) }
    function lastValue(n) { return n < live.length ? fmtLive(live[n]) : "--" }
    function drawChart(g, w, h, n) {
        var now = Date.now() / 1000, span = 60
        g.clearRect(0, 0, w, h)
        g.strokeStyle = th.line; g.lineWidth = 1
        for (var i = 1; i < 4; i++) { var y = Math.round(h * i / 4) + 0.5; g.beginPath(); g.moveTo(0, y); g.lineTo(w, y); g.stroke() }
        var pts = hist.filter(function (p) { return now - p.t <= span && n < p.v.length })
        if (!pts.length) return
        var lo = Infinity, hi = -Infinity
        for (var k = 0; k < pts.length; k++) { var x = pts[k].v[n]; if (x < lo) lo = x; if (x > hi) hi = x }
        var rlo = lo, rhi = hi
        if (hi - lo < 1e-6) { hi += 1; lo -= 1 }
        var pad = (hi - lo) * 0.1; lo -= pad; hi += pad
        g.strokeStyle = th.amber; g.lineWidth = 1.5; g.beginPath()
        for (var q = 0; q < pts.length; q++) {
            var px = w - (now - pts[q].t) / span * w, py = h - (pts[q].v[n] - lo) / (hi - lo) * h
            if (q) g.lineTo(px, py); else g.moveTo(px, py)
        }
        g.stroke()
        g.fillStyle = th.dim; g.font = "11px Consolas"
        g.fillText("max " + fmtLive(rhi), 6, 14); g.fillText("min " + fmtLive(rlo), 6, h - 6)
    }

    // patcher
    function urlToPath(u) { return decodeURIComponent(String(u).replace(/^file:\/{2,3}/, "")) }
    function baseName(p) { var s = String(p || "").split(/[\\/]/); return s[s.length - 1] }
    function patcherRows() {
        var rows = [], cats = {}, order = []
        for (var i = 0; i < patcher.patches.length; i++) {
            var p = patcher.patches[i], c = p.category || "Patches"
            if (!cats[c]) { cats[c] = []; order.push(c) }
            cats[c].push(p)
        }
        for (var j = 0; j < order.length; j++) {
            rows.push({ cat: order[j] })
            for (var k = 0; k < cats[order[j]].length; k++) rows.push({ p: cats[order[j]][k] })
        }
        return rows
    }
    function selectedPatch() { for (var i = 0; i < patcher.patches.length; i++) if (patcher.patches[i].name === patchSel) return patcher.patches[i]; return null }

    // ------------------------------------------------------------------ messages from the core
    Connections {
        target: core
        function onMessage(line) {
            var msg
            try { msg = JSON.parse(line) } catch (e) { return }
            if (msg && msg.type) app.handle(msg)
        }
    }
    function handle(msg) {
        switch (msg.type) {
        case "ready":
            coreAlive = true; version = msg.version || ""
            send({ cmd: "hello" })
            break
        case "hello":
            coreAlive = true; version = msg.version || version; models = msg.models || []
            if (models.length && !models.some(function (m) { return m.id === settings.modelId })) settings.modelId = models[0].id
            send({ cmd: "setModel", id: settings.modelId })
            break
        case "devices": {
            var items = msg.items || []
            devices = items
            var i = -1
            for (var k = 0; k < items.length; k++) if (items[k].id === settings.deviceId) i = k
            if (i < 0) i = items.length ? 0 : -1
            deviceIndex = i
            if (i >= 0 && !connected) { settings.deviceId = items[i].id; send({ cmd: "selectDevice", index: i }) }
            addLog("info", items.length ? "Adapter" + (items.length > 1 ? "s" : "") + " found: " + items.map(function (d) { return d.label }).join(", ") : "No adapter found. Plug in the cable.")
            break
        }
        case "protos": {
            protos = msg.items || []
            if (!protoIdValid()) {
                var jc = null
                for (var p = 0; p < protos.length; p++) if (/jcsbanks/i.test(protos[p].name)) jc = protos[p]
                settings.protoId = protos.length ? (jc || protos[0]).id : -1
            }
            if (settings.protoId >= 0) send({ cmd: "setProto", id: settings.protoId })
            break
        }
        case "status": {
            var was = connected
            connected = !!msg.connected; connecting = false; failed = !!msg.failed
            if (msg.romId) romId = msg.romId
            if (!connected) { live = []; liveTick++; if (was) { maps = []; edited = ({}); editTick++ } }
            if (failed) addLog("warn", "Could not connect. Check that the ignition is ON and the cable is seated, then see the messages above.")
            if (!connected && was) addLog("info", "Disconnected from the ECU.")
            if (connected && !was) setTab("live")
            break
        }
        case "maps": {
            var list = msg.items || []
            for (var q = 0; q < list.length; q++) prep(list[q])
            mut = msg.mut || ({})
            edited = ({}); editTick++
            maps = list
            if (msg.reset) addLog("info", "Live maps reloaded from the ECU.")
            var names = list.map(function (m) { return m.name })
            var open = openMaps.filter(function (n) { return names.indexOf(n) >= 0 })
            if (!open.length) open = names.slice(0, 4)
            openMaps = open; settings.openMaps = JSON.stringify(open); openTick++
            break
        }
        case "live":
            live = msg.v || []
            pushHistory(live)
            liveTick++
            break
        case "cellWritten": {
            var mm = maps[msg.map]; if (!mm) break
            var key = msg.row * mm.cols + msg.col
            mm.cells[key] = msg.value
            mm._lo = Math.min(mm._lo, msg.value); mm._hi = Math.max(mm._hi, msg.value)
            var e = edited; if (!e[msg.map]) e[msg.map] = {}; e[msg.map][key] = true; edited = e
            editTick++
            break
        }
        case "logger":
            logger = msg
            break
        case "patcher":
            patcher = msg
            if (patchSel && !msg.patches.some(function (x) { return x.name === patchSel })) patchSel = ""
            if (!patchSel && msg.patches.length) patchSel = msg.patches[0].name
            break
        case "log":
            addLog(msg.level, msg.text)
            break
        }
    }

    Component.onCompleted: {
        tab = settings.tab
        try { openMaps = JSON.parse(settings.openMaps) } catch (e) { openMaps = [] }
        try { chartSel = JSON.parse(settings.chartSel) } catch (e2) { chartSel = [] }
        addLog("info", "Starting the livemap engine…")
        core.start()
    }

    // ------------------------------------------------------------------ small controls
    component Btn: Button {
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
    component IconBtn: Button {
        id: ib
        property string glyph: ""
        hoverEnabled: true
        implicitWidth: 30; implicitHeight: 30
        padding: 0
        contentItem: Text { text: ib.glyph; color: "#C3CAD4"; font.pixelSize: 13; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
        background: Rectangle { radius: 6; color: "#1C222B"; border.color: ib.hovered ? "#F5A524" : "#262D38" }
    }
    component Combo: ComboBox {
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
    component Check: CheckBox {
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
    component Field: TextField {
        id: tf
        implicitHeight: 38
        color: "#E6E9EE"
        font.pixelSize: 13
        selectByMouse: true
        leftPadding: 10
        background: Rectangle { radius: 8; color: "#1C222B"; border.color: tf.activeFocus ? "#F5A524" : "#2F3846" }
    }
    component Card: Rectangle {
        default property alias content: col.data
        color: "#151A21"; radius: 10; border.color: "#262D38"
        implicitHeight: col.implicitHeight + 32
        ColumnLayout { id: col; anchors.fill: parent; anchors.margins: 16; spacing: 12 }
    }
    component Num: Rectangle {
        property string n: "1"
        width: 24; height: 24; radius: 12; color: "#3A2A10"
        Text { anchors.centerIn: parent; text: parent.n; color: "#F5A524"; font.bold: true; font.pixelSize: 13 }
    }
    component Head: Text { color: "#E6E9EE"; font.pixelSize: 15; font.bold: true }
    component Hint: Text { color: "#9AA4B2"; font.pixelSize: 13; wrapMode: Text.Wrap }
    component Sect: Text { color: "#9AA4B2"; font.pixelSize: 11; font.bold: true; font.letterSpacing: 0.8; font.capitalization: Font.AllUppercase }
    component Badge: Rectangle {
        property string label: ""
        property string kind: ""
        radius: 11
        implicitWidth: bt.implicitWidth + 16; implicitHeight: 22
        color: kind === "ok" ? "#1F3A2C" : kind === "bad" ? "#3B1F1F" : "#1C222B"
        border.color: kind === "ok" ? "#2F855A" : kind === "bad" ? "#9B2C2C" : "#2F3846"
        Text { id: bt; anchors.centerIn: parent; text: parent.label; font.pixelSize: 12; color: parent.kind === "ok" ? "#9AE6B4" : parent.kind === "bad" ? "#FEB2B2" : "#C3CAD4" }
    }
    component Logo: Canvas {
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

    // ------------------------------------------------------------------ app bar and tabs
    header: ColumnLayout {
        spacing: 0
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 56
            color: th.panel
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: th.line }
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16
                spacing: 12
                Logo {}
                Text { text: "Evo Live Map"; color: th.text; font.pixelSize: 15; font.bold: true }
                Text { text: app.version; color: th.dim; font.family: th.mono; font.pixelSize: 11 }
                Item { width: 4 }
                Btn { text: app.connectLabel(); kind: app.connected ? "stop" : "go"; enabled: app.canConnect(); onClicked: app.toggleConnect() }
                Rectangle {
                    radius: 15; color: th.panel2; border.color: th.line
                    implicitHeight: 30; implicitWidth: Math.min(560, pillRow.implicitWidth + 24)
                    Layout.maximumWidth: 560
                    RowLayout {
                        id: pillRow
                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 8
                        Rectangle { width: 8; height: 8; radius: 4; color: app.statusInfo().dot }
                        Text { text: app.statusInfo().text; color: th.text; elide: Text.ElideRight; Layout.fillWidth: true }
                    }
                }
                Btn {
                    text: app.resetArmed ? "Click again to reset" : "Reset RAM to ROM"
                    kind: app.resetArmed ? "warn" : ""
                    enabled: app.connected
                    ToolTip.visible: hovered; ToolTip.text: "Puts the live maps back to the values in the ROM"
                    onClicked: app.resetRam()
                }
                Item { Layout.fillWidth: true }
                Rectangle {
                    visible: app.wbIndex() >= 0
                    radius: 8; color: th.panel2; border.color: th.line
                    implicitHeight: 34; implicitWidth: afrRow.implicitWidth + 24
                    Row {
                        id: afrRow; anchors.centerIn: parent; spacing: 6
                        Text { text: "AFR · ECU wideband"; color: th.dim; font.pixelSize: 11; anchors.baseline: afrVal.baseline }
                        Text { id: afrVal; text: (app.liveTick, app.afrText()); color: th.amber; font.family: th.mono; font.pixelSize: 18; font.bold: true }
                    }
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 42
            color: th.panel
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: th.line }
            Row {
                x: 16; height: parent.height; spacing: 4
                Repeater {
                    model: app.tabs
                    Item {
                        id: tabItem
                        property bool on: app.tab === modelData[0]
                        width: tl.implicitWidth + 28; height: parent.height
                        Row {
                            id: tl; anchors.centerIn: parent; spacing: 6
                            Rectangle { width: 8; height: 8; radius: 4; color: "#F56565"; visible: modelData[0] === "logger" && app.logger.recording; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: modelData[1]; color: tabItem.on ? th.text : th.dim; font.bold: tabItem.on }
                        }
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 2; color: th.amber; visible: tabItem.on }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: app.setTab(modelData[0]) }
                    }
                }
            }
        }
    }

    footer: Rectangle {
        visible: app.tab === "live"
        height: visible ? 40 : 0
        color: th.panel
        Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: th.line }
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 20
            Repeater {
                model: app.mutList()
                Text {
                    textFormat: Text.StyledText
                    font.family: th.mono; font.pixelSize: 12; color: th.text
                    text: "<font color='" + th.dim + "'>" + app.esc(modelData.name) + "</font> " + (app.liveTick, app.lastValue(modelData.n))
                }
            }
            Text { visible: !app.mutList().length; text: app.connected ? "Waiting for live values…" : "Live values appear here when connected."; color: th.dim }
            Item { Layout.fillWidth: true }
            Text { text: (app.editTick, app.editedCount() ? app.editedCount() + " cell" + (app.editedCount() > 1 ? "s" : "") + " changed in RAM this session" : ""); color: th.dim }
        }
    }

    // ------------------------------------------------------------------ pages
    StackLayout {
        anchors.fill: parent
        currentIndex: ["connect", "live", "logger", "patcher", "about"].indexOf(app.tab)

        // ---------------- Connect & Setup
        Flickable {
            id: connectPage
            clip: true
            contentHeight: cRow.implicitHeight + 56
            ScrollBar.vertical: ScrollBar {}
            RowLayout {
                id: cRow
                width: Math.min(connectPage.width - 48, 1240)
                x: Math.max(24, (connectPage.width - width) / 2); y: 28
                spacing: 24
                ColumnLayout {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    spacing: 16
                    Text { text: "Connect to the ECU"; color: th.text; font.pixelSize: 22; font.bold: true }
                    Text { text: "Three steps. Your choices are remembered, so next time you only press Connect ECU."; color: th.soft; wrapMode: Text.Wrap; Layout.fillWidth: true }
                    Card {
                        Layout.fillWidth: true
                        RowLayout { spacing: 10; Num { n: "1" } Head { text: "Adapter" } Item { Layout.fillWidth: true } Text { text: app.devices.length ? "Found" : "Not found"; color: app.devices.length ? th.green : th.red } }
                        Text { text: "Cable"; color: th.dim }
                        Combo {
                            Layout.fillWidth: true
                            enabled: !app.connected && !app.connecting && app.devices.length > 0
                            model: app.devices.length ? app.devices : [{ label: "No adapter found" }]
                            textRole: "label"
                            currentIndex: app.devices.length ? app.deviceIndex : 0
                            onActivated: app.selectDevice(index)
                        }
                        Hint { visible: !app.devices.length; text: "Plug in the OpenPort. The list updates by itself."; Layout.fillWidth: true }
                    }
                    Card {
                        Layout.fillWidth: true
                        RowLayout { spacing: 10; Num { n: "2" } Head { text: "ECU" } }
                        GridLayout {
                            Layout.fillWidth: true; columns: 2; columnSpacing: 12; rowSpacing: 6
                            Text { text: "ECU type"; color: th.dim }
                            Text { text: "RAM patch in the ROM"; color: th.dim }
                            Combo {
                                Layout.fillWidth: true
                                enabled: !app.connected && !app.connecting
                                model: app.models; textRole: "name"
                                currentIndex: { for (var i = 0; i < app.models.length; i++) if (app.models[i].id === settings.modelId) return i; return -1 }
                                onActivated: { settings.modelId = app.models[index].id; app.protos = []; app.send({ cmd: "setModel", id: settings.modelId }) }
                            }
                            Combo {
                                Layout.fillWidth: true
                                enabled: !app.connected && !app.connecting && app.protos.length > 0
                                model: app.protos.length ? app.protos : [{ name: "Waiting for the ECU type…" }]
                                textRole: "name"
                                currentIndex: { for (var i = 0; i < app.protos.length; i++) if (app.protos[i].id === settings.protoId) return i; return 0 }
                                onActivated: { if (!app.protos.length) return; settings.protoId = app.protos[index].id; app.send({ cmd: "setProto", id: settings.protoId }) }
                            }
                        }
                    }
                    Card {
                        Layout.fillWidth: true
                        RowLayout { spacing: 10; Num { n: "3" } Head { text: "Wideband" } Text { text: "(optional)"; color: th.dim } }
                        GridLayout {
                            Layout.fillWidth: true; columns: 2; columnSpacing: 12; rowSpacing: 6
                            Text { text: "Source"; color: th.dim }
                            Text { text: "Controller"; color: th.dim }
                            Combo {
                                Layout.fillWidth: true
                                model: [{ id: "ecu", label: "From the ECU (rear O2 input)" }, { id: "none", label: "None" }]
                                textRole: "label"
                                currentIndex: settings.wbSource === "none" ? 1 : 0
                                onActivated: settings.wbSource = index === 1 ? "none" : "ecu"
                            }
                            Combo {
                                Layout.fillWidth: true
                                enabled: settings.wbSource === "ecu"
                                model: app.wbPresets; textRole: "label"
                                currentIndex: { for (var i = 0; i < app.wbPresets.length; i++) if (app.wbPresets[i].id === settings.wbPreset) return i; return 0 }
                                onActivated: settings.wbPreset = app.wbPresets[index].id
                            }
                            Text { visible: settings.wbSource === "ecu" && settings.wbPreset === "custom"; text: "AFR at 0 V"; color: th.dim }
                            Text { visible: settings.wbSource === "ecu" && settings.wbPreset === "custom"; text: "AFR at 5 V"; color: th.dim }
                            Field {
                                visible: settings.wbSource === "ecu" && settings.wbPreset === "custom"; Layout.fillWidth: true
                                text: String(settings.wbA0); validator: DoubleValidator {}
                                onEditingFinished: settings.wbA0 = Number(text)
                            }
                            Field {
                                visible: settings.wbSource === "ecu" && settings.wbPreset === "custom"; Layout.fillWidth: true
                                text: String(settings.wbA5); validator: DoubleValidator {}
                                onEditingFinished: settings.wbA5 = Number(text)
                            }
                        }
                        Hint { Layout.fillWidth: true; text: "Reads the wideband wired to the ECU's rear O2 input (the O2Sensor2 live value). It starts and stops with the ECU connection." }
                    }
                    Btn {
                        text: app.connectLabel(); kind: app.connected ? "stop" : "go"; enabled: app.canConnect()
                        implicitHeight: 46; leftPadding: 28; rightPadding: 28; font.pixelSize: 15
                        onClicked: app.toggleConnect()
                    }
                }
                ColumnLayout {
                    Layout.preferredWidth: 400; Layout.alignment: Qt.AlignTop
                    spacing: 10
                    RowLayout {
                        Layout.fillWidth: true
                        Head { text: "Connection log" }
                        Item { Layout.fillWidth: true }
                        Check { text: "Technical details"; checked: settings.showTech; onToggled: settings.showTech = checked }
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.max(260, app.height - 250)
                        color: "#0A0D11"; radius: 10; border.color: th.line
                        ListView {
                            id: logView
                            anchors.fill: parent; anchors.margins: 10
                            clip: true
                            model: logModel
                            spacing: 2
                            ScrollBar.vertical: ScrollBar {}
                            onCountChanged: Qt.callLater(positionViewAtEnd)
                            delegate: Text {
                                width: logView.width - 12
                                visible: model.level !== "debug" || settings.showTech
                                height: visible ? implicitHeight : 0
                                wrapMode: Text.Wrap
                                textFormat: Text.StyledText
                                font.family: th.mono; font.pixelSize: 12
                                color: model.level === "debug" ? th.faint : model.level === "warn" ? th.red : (/^(Connected|ECU answered|ECU identified)/.test(model.msg) ? th.green : th.soft)
                                text: "<font color='" + th.dim + "'>" + model.t + "</font>&nbsp;&nbsp;" + (model.level === "warn" && !/^WARNING/.test(model.msg) ? "WARNING: " : "") + app.esc(model.msg)
                            }
                        }
                    }
                }
            }
        }

        // ---------------- Live Map
        RowLayout {
            spacing: 0
            Rectangle {
                Layout.preferredWidth: 276; Layout.fillHeight: true
                color: th.side
                Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: th.line }
                Flickable {
                    anchors.fill: parent; anchors.margins: 16
                    clip: true; contentHeight: sideCol.implicitHeight
                    ColumnLayout {
                        id: sideCol
                        width: parent.width
                        spacing: 16
                        ColumnLayout {
                            spacing: 8
                            Sect { text: "Layout" }
                            Flow {
                                Layout.fillWidth: true; spacing: 6
                                Repeater {
                                    model: app.layouts
                                    Rectangle {
                                        property bool on: settings.layout === modelData[0]
                                        width: Math.max(44, lt.implicitWidth + 16); height: 34; radius: 6
                                        color: on ? th.amberBg : th.panel2; border.color: on ? "#B7791F" : th.line
                                        Text { id: lt; anchors.centerIn: parent; text: modelData[1]; color: parent.on ? th.amber : th.soft; font.family: th.mono; font.pixelSize: 12 }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: settings.layout = modelData[0] }
                                        ToolTip.visible: lma.containsMouse; ToolTip.text: modelData[2]
                                        MouseArea { id: lma; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                    }
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            Sect { text: "Live maps in RAM"; bottomPadding: 6 }
                            Hint { visible: !app.maps.length; Layout.fillWidth: true; text: app.connected ? "This ROM's definition file has no live maps." : "Connect to the ECU to load the maps." }
                            Repeater {
                                model: app.mapCats()
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 2
                                    Text { text: modelData.name; color: th.dim; font.pixelSize: 11; topPadding: 8 }
                                    Repeater {
                                        model: modelData.ids
                                        Rectangle {
                                            id: mitem
                                            property int mi: modelData
                                            Layout.fillWidth: true; height: 34; radius: 6; color: th.panel2
                                            RowLayout {
                                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                                                Check {
                                                    Layout.fillWidth: true
                                                    text: app.maps[mitem.mi] ? app.maps[mitem.mi].name : ""
                                                    checked: (app.openTick, app.maps[mitem.mi] ? app.isOpen(app.maps[mitem.mi].name) : false)
                                                    onToggled: {
                                                        app.setOpen(app.maps[mitem.mi].name, checked)
                                                        checked = Qt.binding(function () { return (app.openTick, app.maps[mitem.mi] ? app.isOpen(app.maps[mitem.mi].name) : false) })
                                                    }
                                                }
                                                Text { visible: (app.poppedTick, !!app.popWins[mitem.mi]); text: "own window"; color: th.teal; font.pixelSize: 11 }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: helpCol.implicitHeight + 24
                            radius: 8; color: th.card; border.color: th.line
                            ColumnLayout {
                                id: helpCol
                                anchors.fill: parent; anchors.margins: 12; spacing: 4
                                Text { text: "How to edit live"; color: th.text; font.bold: true }
                                Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: th.soft; text: "1. Tick maps to show them. The pop-out button opens one in its own window." }
                                Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: th.soft; textFormat: Text.StyledText; text: "2. The <font color='#4FD1C5'>teal</font> cell is where the engine is now." }
                                Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: th.soft; text: "3. Click a cell, type a value, press Enter. It goes to the ECU's RAM at once. PgUp / PgDn step the value." }
                                Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: th.soft; textFormat: Text.StyledText; text: "4. An <font color='#F5A524'>amber</font> bar marks cells you changed. RAM is lost at key-off: copy final values into your ROM in ECUFlash." }
                            }
                        }
                    }
                }
            }
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                Text {
                    anchors.centerIn: parent; horizontalAlignment: Text.AlignHCenter
                    visible: !app.connected || !app.maps.length || !panes.vis.length
                    color: th.dim; lineHeight: 1.4
                    text: !app.connected ? "Not connected.\nConnect on the Connect & Setup tab, or press Connect ECU at the top."
                        : !app.maps.length ? "This ROM's definition file has no live (RAM) maps." : "Tick a map in the list to show it here."
                }
                GridLayout {
                    id: panes
                    property bool isPop: false
                    property var vis: (app.openTick, app.poppedTick, app.maps, app.visibleMaps())
                    anchors.fill: parent; anchors.margins: 12
                    visible: app.connected && vis.length > 0
                    columns: app.gridCols(vis.length)
                    rowSpacing: 12; columnSpacing: 12
                    Repeater { model: panes.vis; delegate: paneComp }
                }
            }
        }

        // ---------------- Logger
        RowLayout {
            spacing: 0
            Rectangle {
                Layout.preferredWidth: 300; Layout.fillHeight: true
                color: th.side
                Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: th.line }
                Flickable {
                    anchors.fill: parent; anchors.margins: 16
                    clip: true; contentHeight: lgCol.implicitHeight
                    ColumnLayout {
                        id: lgCol
                        width: parent.width; spacing: 16
                        Card {
                            Layout.fillWidth: true
                            RowLayout { Layout.fillWidth: true; Head { text: "Recording" } Item { Layout.fillWidth: true } Text { visible: app.logger.recording; text: "● REC"; color: "#FC8181"; font.bold: true; font.pixelSize: 12 } }
                            Btn {
                                Layout.fillWidth: true; implicitHeight: 46; font.pixelSize: 15
                                text: app.logger.recording ? "Stop logging" : "Start logging"
                                kind: app.logger.recording ? "stop" : "go"
                                enabled: app.connected || app.logger.recording
                                onClicked: app.send({ cmd: app.logger.recording ? "loggerStop" : "loggerStart" })
                            }
                            Hint { Layout.fillWidth: true; text: app.connected ? "Saves every live value from the ECU, at the full update rate, to a CSV file you can open in Excel or a log viewer." : "Connect to the ECU first." }
                            RowLayout { Layout.fillWidth: true; Text { text: "Time"; color: th.dim } Item { Layout.fillWidth: true } Text { text: app.fmtDur(app.logger.seconds); color: th.text; font.family: th.mono; font.bold: true } }
                            RowLayout { Layout.fillWidth: true; Text { text: "Rows"; color: th.dim } Item { Layout.fillWidth: true } Text { text: String(app.logger.rows); color: th.text; font.family: th.mono; font.bold: true } }
                            Text { text: "File"; color: th.dim }
                            Text { Layout.fillWidth: true; text: app.logger.path || "Documents\\Evo Live Map\\Logs"; color: th.soft; font.family: th.mono; font.pixelSize: 11; wrapMode: Text.WrapAnywhere }
                            Btn {
                                text: "Show in folder"; enabled: !!app.logger.path
                                onClicked: { var p = String(app.logger.path).replace(/\\/g, "/"); Qt.openUrlExternally("file:///" + p.slice(0, p.lastIndexOf("/"))) }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            Sect { text: "Channels to chart"; bottomPadding: 6 }
                            Hint { visible: !app.mutList().length; Layout.fillWidth: true; text: "The channel list comes from the definition file once connected." }
                            Repeater {
                                model: app.mutList()
                                Rectangle {
                                    id: chItem
                                    property int n: modelData.n
                                    Layout.fillWidth: true; height: 34; radius: 6; color: th.panel2
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                                        Check {
                                            Layout.fillWidth: true; text: modelData.name
                                            checked: app.chartSel.indexOf(chItem.n) >= 0
                                            onToggled: { app.setChart(chItem.n, checked); checked = Qt.binding(function () { return app.chartSel.indexOf(chItem.n) >= 0 }) }
                                        }
                                        Text { text: (app.liveTick, app.lastValue(chItem.n)); color: th.teal; font.family: th.mono; font.pixelSize: 11 }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                Text {
                    anchors.centerIn: parent; visible: !app.chartChannels().length; color: th.dim
                    text: app.connected ? "Tick channels on the left to chart them." : "Connect to the ECU to see live values."
                }
                Flickable {
                    id: chartFlick
                    anchors.fill: parent; anchors.margins: 12
                    clip: true; contentHeight: chartGrid.implicitHeight
                    ScrollBar.vertical: ScrollBar {}
                    GridLayout {
                        id: chartGrid
                        width: chartFlick.width
                        columns: Math.max(1, Math.floor(chartFlick.width / 420))
                        rowSpacing: 12; columnSpacing: 12
                        Repeater {
                            model: app.chartChannels()
                            Rectangle {
                                id: chartCard
                                property int n: modelData
                                Layout.fillWidth: true
                                implicitHeight: 196
                                color: th.panel; radius: 10; border.color: th.line
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 6
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: app.mut[chartCard.n] || ("MUT " + chartCard.n); color: th.text; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Text { text: (app.liveTick, app.lastValue(chartCard.n)); color: th.amber; font.family: th.mono; font.pixelSize: 18 }
                                    }
                                    Canvas {
                                        id: cv
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        onPaint: app.drawChart(getContext("2d"), width, height, chartCard.n)
                                        Connections { target: app; enabled: app.tab === "logger"; function onLiveTickChanged() { cv.requestPaint() } }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---------------- Patcher
        Flickable {
            id: patcherPage
            clip: true
            contentHeight: pRow.implicitHeight + 56
            ScrollBar.vertical: ScrollBar {}
            RowLayout {
                id: pRow
                width: Math.min(patcherPage.width - 48, 1240)
                x: Math.max(24, (patcherPage.width - width) / 2); y: 28
                spacing: 24
                ColumnLayout {
                    Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                    spacing: 16
                    Text { text: "Patcher"; color: th.text; font.pixelSize: 22; font.bold: true }
                    Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: th.soft; text: "Apply or undo the patches in a definition file on a ROM file (.bin). Nothing is written to the ECU here: flash the saved ROM with ECUFlash." }
                    Card {
                        Layout.fillWidth: true
                        RowLayout { spacing: 10; Num { n: "1" } Head { text: "Files" } }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Text { text: "Definition (XML)"; color: th.dim; Layout.preferredWidth: 130 }
                            Text { Layout.fillWidth: true; text: app.baseName(app.patcher.xml) || "None chosen"; color: th.text; font.family: th.mono; font.pixelSize: 12; elide: Text.ElideMiddle }
                            Btn { text: "Choose…"; onClicked: xmlDialog.open() }
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 12
                            Text { text: "ROM file"; color: th.dim; Layout.preferredWidth: 130 }
                            Text { Layout.fillWidth: true; text: app.patcher.rom ? app.baseName(app.patcher.rom) + " (" + app.patcher.romSize + " bytes)" : "None chosen"; color: th.text; font.family: th.mono; font.pixelSize: 12; elide: Text.ElideMiddle }
                            Btn { text: "Choose…"; onClicked: romDialog.open() }
                        }
                    }
                    Card {
                        Layout.fillWidth: true
                        RowLayout { spacing: 10; Num { n: "2" } Head { text: "Patches" } Text { text: String(app.patcher.patches.length); color: th.dim } }
                        Hint { visible: !app.patcher.patches.length; Layout.fillWidth: true; text: app.patcher.xml ? "No patches in this definition file." : "Choose a definition file with patches (bloblist tables)." }
                        Repeater {
                            model: app.patcherRows()
                            Rectangle {
                                id: prow
                                property var row: modelData
                                property bool isCat: row.cat !== undefined
                                property bool sel: !isCat && row.p.name === app.patchSel
                                Layout.fillWidth: true
                                implicitHeight: isCat ? 30 : 52
                                color: sel ? th.panel2 : (pma.containsMouse && !isCat ? "#181D24" : "transparent")
                                radius: 6
                                Text { visible: prow.isCat; anchors.bottom: parent.bottom; anchors.bottomMargin: 4; text: prow.isCat ? String(prow.row.cat).toUpperCase() : ""; color: th.dim; font.pixelSize: 11; font.bold: true; font.letterSpacing: 0.8 }
                                MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true; enabled: !prow.isCat; onClicked: app.patchSel = prow.row.p.name }
                                RowLayout {
                                    visible: !prow.isCat
                                    anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 12
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 2
                                        Text { Layout.fillWidth: true; text: prow.isCat ? "" : prow.row.p.name; color: th.text; elide: Text.ElideRight }
                                        Text { text: prow.isCat ? "" : "0x" + prow.row.p.addr + " · " + prow.row.p.len + " bytes"; color: th.dim; font.family: th.mono; font.pixelSize: 11 }
                                    }
                                    Badge { label: prow.isCat ? "" : (app.pstatus[prow.row.p.status] || [prow.row.p.status, ""])[0]; kind: prow.isCat ? "" : (app.pstatus[prow.row.p.status] || ["", ""])[1] }
                                    Btn {
                                        visible: !prow.isCat && prow.row.p.status === "original"
                                        text: "Apply"; kind: "go"; implicitHeight: 28; font.pixelSize: 12
                                        onClicked: app.send({ cmd: "patcherApply", names: [prow.row.p.name] })
                                    }
                                    Btn {
                                        visible: !prow.isCat && prow.row.p.status === "patched"
                                        text: "Undo"; implicitHeight: 28; font.pixelSize: 12
                                        onClicked: app.send({ cmd: "patcherUndo", names: [prow.row.p.name] })
                                    }
                                    Btn {
                                        visible: !prow.isCat && prow.row.p.status === "mismatch"
                                        text: app.forceArm === (prow.isCat ? "" : prow.row.p.name) ? "Click again to apply anyway" : "Apply anyway…"
                                        kind: app.forceArm === (prow.isCat ? "" : prow.row.p.name) ? "warn" : ""
                                        implicitHeight: 28; font.pixelSize: 12
                                        onClicked: {
                                            var n = prow.row.p.name
                                            if (app.forceArm !== n) { app.forceArm = n; forceTimer.restart(); return }
                                            app.forceArm = ""; app.send({ cmd: "patcherApply", names: [n], force: true })
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Card {
                        Layout.fillWidth: true
                        RowLayout {
                            spacing: 10; Num { n: "3" } Head { text: "Save" } Item { Layout.fillWidth: true }
                            Text { text: app.patcher.dirty ? "Unsaved changes" : (app.patcher.rom ? "No unsaved changes" : ""); color: app.patcher.dirty ? th.red : th.green }
                        }
                        Flow {
                            Layout.fillWidth: true; spacing: 8
                            Btn { text: "Save as…"; kind: "go"; enabled: !!app.patcher.rom; onClicked: saveDialog.open() }
                            Btn {
                                text: app.overwriteArm ? "Click again to overwrite" : "Save over the original"
                                kind: app.overwriteArm ? "warn" : ""
                                enabled: app.patcher.dirty
                                onClicked: {
                                    if (!app.overwriteArm) { app.overwriteArm = true; overwriteTimer.restart(); return }
                                    app.overwriteArm = false; app.send({ cmd: "patcherSave" })
                                }
                            }
                            Btn { text: "Discard changes"; enabled: app.patcher.dirty; onClicked: app.send({ cmd: "patcherRevert" }) }
                        }
                        Hint { Layout.fillWidth: true; text: "Save as… keeps your original ROM file untouched." }
                    }
                }
                ColumnLayout {
                    Layout.preferredWidth: 380; Layout.alignment: Qt.AlignTop
                    Card {
                        id: detailCard
                        Layout.fillWidth: true
                        property var sp: app.selectedPatch()
                        Hint { visible: !detailCard.sp; text: "Select a patch to see its bytes." }
                        Head { visible: !!detailCard.sp; text: detailCard.sp ? detailCard.sp.name : ""; Layout.fillWidth: true; wrapMode: Text.Wrap }
                        RowLayout { visible: !!detailCard.sp; Layout.fillWidth: true; Text { text: "Address"; color: th.dim } Item { Layout.fillWidth: true } Text { text: detailCard.sp ? "0x" + detailCard.sp.addr : ""; color: th.text; font.family: th.mono } }
                        RowLayout { visible: !!detailCard.sp; Layout.fillWidth: true; Text { text: "Length"; color: th.dim } Item { Layout.fillWidth: true } Text { text: detailCard.sp ? detailCard.sp.len + " bytes" : ""; color: th.text; font.family: th.mono } }
                        Repeater {
                            model: [["Original bytes", "original"], ["Patched bytes", "patched"], ["In this ROM now", "current"]]
                            ColumnLayout {
                                visible: !!detailCard.sp
                                Layout.fillWidth: true; spacing: 4
                                Sect { text: modelData[0] }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: hexText.implicitHeight + 16
                                    color: "#0A0D11"; radius: 8; border.color: th.line
                                    Text {
                                        id: hexText
                                        anchors.fill: parent; anchors.margins: 8
                                        text: detailCard.sp ? (detailCard.sp[modelData[1]] || "—") : ""
                                        color: th.soft; font.family: th.mono; font.pixelSize: 12; wrapMode: Text.WrapAnywhere
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---------------- About
        Item {
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(560, parent.width - 48)
                implicitHeight: aboutCol.implicitHeight + 32
                color: th.panel; radius: 10; border.color: th.line
                ColumnLayout {
                    id: aboutCol
                    anchors.fill: parent; anchors.margins: 16; spacing: 12
                    RowLayout { spacing: 10; Logo {} Head { text: "Evo Live Map" } Text { text: app.version; color: th.dim; font.family: th.mono; font.pixelSize: 11 } }
                    Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: th.text; textFormat: Text.StyledText; text: "A new front end for <b>livemap</b> by eulle@ya.ru (DowJhob). Underneath it is the same livemap engine with OpenPort, J2534 and DMA support." }
                    Text { Layout.fillWidth: true; wrapMode: Text.Wrap; color: th.text; text: "DMA logging for Mitsubishi by John Banks (jcsbanks) on evolutionM.net." }
                    Hint { Layout.fillWidth: true; text: "This is the Qt Quick build. Definition files are read from the xml folder next to this app. Name them after the ROM ID, for example 8859F715-elm.xml." }
                }
            }
        }
    }

    // ------------------------------------------------------------------ file dialogs (Patcher)
    FileDialog {
        id: xmlDialog
        title: "Choose a definition file"
        nameFilters: ["Definition files (*.xml)"]
        folder: appDirUrl + "/xml"
        onAccepted: app.send({ cmd: "patcherLoad", xml: app.urlToPath(fileUrl) })
    }
    FileDialog {
        id: romDialog
        title: "Choose a ROM file"
        nameFilters: ["ROM files (*.bin *.hex)"]
        onAccepted: app.send({ cmd: "patcherLoad", rom: app.urlToPath(fileUrl) })
    }
    FileDialog {
        id: saveDialog
        title: "Save the patched ROM"
        selectExisting: false
        defaultSuffix: "bin"
        nameFilters: ["ROM files (*.bin)"]
        onAccepted: app.send({ cmd: "patcherSave", path: app.urlToPath(fileUrl) })
    }

    // ------------------------------------------------------------------ one map pane (split view and pop-out windows)
    Component {
        id: paneComp
        Rectangle {
            id: pane
            property int mi: modelData
            property var m: (app.maps, app.maps[mi])
            readonly property bool pop: parent !== null && parent.isPop === true
            anchors.fill: pop ? parent : undefined
            Layout.fillWidth: true; Layout.fillHeight: true
            Layout.preferredWidth: 100; Layout.preferredHeight: 100
            color: th.panel; radius: pop ? 0 : 10; border.width: pop ? 0 : 1; border.color: th.line
            clip: true
            focus: true
            readonly property int cellW: 46
            readonly property int cellH: 22
            readonly property int hdrW: 54
            property int liveRow: -1
            property int liveCol: -1
            property int selRow: -1
            property int selCol: -1
            property bool editing: false
            property string liveTxt: ""

            function updateLive() {
                var v = app.live
                if (!m || !v.length || m.xMut < 0 || m.xMut >= v.length) { liveRow = -1; liveCol = -1; liveTxt = ""; return }
                var hasY = m.rows > 1 && m.yMut >= 0 && m.yMut < v.length
                liveCol = app.nearest(m.x, v[m.xMut])
                liveRow = hasY ? app.nearest(m.y, v[m.yMut]) : 0
                liveTxt = "now " + (hasY ? app.fmt(v[m.yMut], m.yFormat) + " · " : "") + app.fmt(v[m.xMut], m.xFormat)
            }
            Connections { target: app; function onLiveTickChanged() { pane.updateLive() } }
            Component.onCompleted: updateLive()

            function select(r, c) {
                if (editing) commitEdit()
                selRow = r; selCol = c
                pane.forceActiveFocus()
                var cx = 8 + hdrW + 2 + c * (cellW + 2), cy = 4 + 22 + r * (cellH + 2)
                if (cx < flick.contentX) flick.contentX = cx
                else if (cx + cellW > flick.contentX + flick.width) flick.contentX = cx + cellW - flick.width + 8
                if (cy < flick.contentY) flick.contentY = cy
                else if (cy + cellH > flick.contentY + flick.height) flick.contentY = cy + cellH - flick.height + 8
            }
            function startEdit(seed) {
                if (selRow < 0 || !app.connected || !m || editing) return
                editor.text = seed !== undefined ? seed : app.fmt(m.cells[selRow * m.cols + selCol], m.format)
                editing = true
                editor.forceActiveFocus()
                if (seed === undefined) editor.selectAll(); else editor.cursorPosition = editor.text.length
            }
            function commitEdit() {
                if (!editing) return
                editing = false
                var raw = editor.text.trim().replace(",", ".")
                pane.forceActiveFocus()
                if (raw === "") return
                var v = parseFloat(raw)
                if (!isFinite(v)) { app.addLog("warn", '"' + raw + '" is not a number.'); return }
                if (v === m.cells[selRow * m.cols + selCol]) return
                app.writeCell(mi, selRow, selCol, v)
            }
            function cancelEdit() { editing = false; pane.forceActiveFocus() }
            function moveSel(dr, dc) {
                if (!m || selRow < 0) return
                select(Math.max(0, Math.min(m.rows - 1, selRow + dr)), Math.max(0, Math.min(m.cols - 1, selCol + dc)))
            }
            function step(dir) {
                if (!m || selRow < 0 || !app.connected) return
                var k = selRow * m.cols + selCol
                var inc = m.inc > 0 ? m.inc : Math.pow(10, -app.decimals(m.format))
                app.writeCell(mi, selRow, selCol, +(m.cells[k] + dir * inc).toFixed(6))
            }
            Keys.onPressed: {
                if (editing || selRow < 0) return
                var k = event.key
                if (k === Qt.Key_Up) moveSel(-1, 0)
                else if (k === Qt.Key_Down) moveSel(1, 0)
                else if (k === Qt.Key_Left) moveSel(0, -1)
                else if (k === Qt.Key_Right) moveSel(0, 1)
                else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_F2) startEdit()
                else if (k === Qt.Key_PageUp) step(1)
                else if (k === Qt.Key_PageDown) step(-1)
                else if (/^[0-9.\-]$/.test(event.text)) startEdit(event.text)
                else return
                event.accepted = true
            }

            ColumnLayout {
                anchors.fill: parent; anchors.margins: pane.pop ? 0 : 1
                spacing: 0
                RowLayout {
                    Layout.fillWidth: true; Layout.preferredHeight: 44
                    Layout.leftMargin: 12; Layout.rightMargin: 8
                    spacing: 8
                    Text { text: pane.m ? pane.m.name : ""; color: th.text; font.bold: true; elide: Text.ElideRight; Layout.maximumWidth: pane.width * 0.5 }
                    Text { text: pane.m ? pane.m.category : ""; color: th.dim; font.pixelSize: 11 }
                    Item { Layout.fillWidth: true }
                    Text { text: pane.liveTxt; color: th.teal; font.family: th.mono; font.pixelSize: 11 }
                    IconBtn { visible: !pane.pop; glyph: "↗"; ToolTip.visible: hovered; ToolTip.text: "Pop out to its own window"; onClicked: app.popOut(pane.mi) }
                    IconBtn { visible: !pane.pop; glyph: "✕"; ToolTip.visible: hovered; ToolTip.text: "Close"; onClicked: if (pane.m) app.setOpen(pane.m.name, false) }
                }
                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: th.line }
                Flickable {
                    id: flick
                    Layout.fillWidth: true; Layout.fillHeight: true
                    clip: true
                    contentWidth: grid.width + 16; contentHeight: grid.height + 12
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: ScrollBar {}
                    ScrollBar.horizontal: ScrollBar {}
                    Column {
                        id: grid
                        x: 8; y: 4; spacing: 2
                        Row {
                            spacing: 2
                            Text { width: pane.hdrW; height: 20; text: pane.m ? app.shortName(pane.m.yName) : ""; color: th.dim; font.pixelSize: 10; verticalAlignment: Text.AlignVCenter }
                            Repeater {
                                model: pane.m ? pane.m.cols : 0
                                Text {
                                    width: pane.cellW; height: 20
                                    text: app.fmt(pane.m.x[index], pane.m.xFormat)
                                    color: index === pane.liveCol ? th.teal : th.dim; font.bold: index === pane.liveCol
                                    font.family: th.mono; font.pixelSize: 11
                                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                }
                            }
                        }
                        Repeater {
                            model: pane.m ? pane.m.rows : 0
                            Row {
                                id: rowItem
                                property int r: index
                                spacing: 2
                                Text {
                                    width: pane.hdrW; height: pane.cellH; rightPadding: 6
                                    text: pane.m.rows > 1 ? app.fmt(pane.m.y[rowItem.r], pane.m.yFormat) : ""
                                    color: rowItem.r === pane.liveRow ? th.teal : th.dim; font.bold: rowItem.r === pane.liveRow
                                    font.family: th.mono; font.pixelSize: 11
                                    horizontalAlignment: Text.AlignRight; verticalAlignment: Text.AlignVCenter
                                }
                                Repeater {
                                    model: pane.m.cols
                                    Rectangle {
                                        id: cell
                                        property int c: index
                                        property int k: rowItem.r * pane.m.cols + c
                                        property real v: (app.editTick, pane.m.cells[k])
                                        property bool isLive: rowItem.r === pane.liveRow && c === pane.liveCol
                                        property bool isSel: rowItem.r === pane.selRow && c === pane.selCol
                                        property bool isEd: (app.editTick, app.isEdited(pane.mi, k))
                                        width: pane.cellW; height: pane.cellH; radius: 3
                                        color: app.cellBg(pane.m, v)
                                        Rectangle { visible: cell.isEd; anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.leftMargin: 2; anchors.rightMargin: 2; height: 3; color: th.amber }
                                        Rectangle { visible: cell.isLive || cell.isSel; anchors.fill: parent; radius: 3; color: "transparent"; border.width: 2; border.color: cell.isSel ? th.amber : th.teal }
                                        Text {
                                            anchors.centerIn: parent
                                            visible: !(pane.editing && cell.isSel)
                                            text: app.fmt(cell.v, pane.m.format)
                                            color: "#F4F6F8"; font.family: th.mono; font.pixelSize: 11; font.bold: cell.isLive
                                        }
                                        MouseArea { anchors.fill: parent; onPressed: pane.select(rowItem.r, cell.c); onDoubleClicked: pane.startEdit() }
                                    }
                                }
                            }
                        }
                    }
                    TextField {
                        id: editor
                        visible: pane.editing
                        x: 8 + pane.hdrW + 2 + Math.max(0, pane.selCol) * (pane.cellW + 2)
                        y: 4 + 22 + Math.max(0, pane.selRow) * (pane.cellH + 2)
                        width: pane.cellW; height: pane.cellH
                        padding: 0
                        horizontalAlignment: Text.AlignHCenter
                        font.family: th.mono; font.pixelSize: 11
                        color: th.text
                        selectByMouse: true
                        background: Rectangle { color: th.bg; border.color: th.amber; radius: 3 }
                        onAccepted: pane.commitEdit()
                        Keys.onEscapePressed: pane.cancelEdit()
                        Keys.onTabPressed: { pane.commitEdit(); pane.moveSel(0, 1) }
                        onActiveFocusChanged: if (!activeFocus && pane.editing) pane.commitEdit()
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ pop-out window
    Component {
        id: popoutComp
        Window {
            id: pw
            property int mapIndex: -1
            width: 820; height: 560
            minimumWidth: 420; minimumHeight: 260
            visible: true
            color: th.bg
            title: (app.maps[mapIndex] ? app.maps[mapIndex].name : "Map") + " · Evo Live Map"
            Item {
                anchors.fill: parent
                property bool isPop: true
                Repeater { model: (app.maps, app.maps[pw.mapIndex] ? [pw.mapIndex] : []); delegate: paneComp }
                Text {
                    anchors.centerIn: parent; horizontalAlignment: Text.AlignHCenter
                    visible: !app.maps[pw.mapIndex]; color: th.dim
                    text: app.connected ? "Loading the map…" : "Not connected.\nThis window shows the map again when the ECU is connected."
                }
            }
            onClosing: app.dock(mapIndex)
        }
    }
}
