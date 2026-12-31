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
        property string wbPort: ""
        property string wbProto: "aem"
        property string chartSel: "[]"
        property string logFiles: "null"
        property string logSel: "null"
        property string charts: "[]"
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
    // EvoScan channels (Logger)
    property var lc: ({ found: [], files: [], items: [], skipped: [], mutTable: "", direct: false })
    property bool lcSeen: false
    property bool lcSelSent: false
    property string lcFilter: ""
    property int lmon: -1
    property var lv: ({})
    property real lhz: 0
    property int lvTick: 0
    property var ehist: []
    property var charts: []
    // Wideband read by the app (serial controller or OpenPort 2.0 jack)
    property var wbv: ({ state: "stopped", text: "", afr: null, lambda: null, status: -1, statusText: "", fresh: false })
    property var wbPorts: []
    property bool wbOp20: false
    property var whist: []
    property int wbTick: 0
    readonly property var wbProtos: [{ id: "aem", label: "AEM (9600 baud, text)" }, { id: "innovate", label: "Innovate MTS (LC-1, LC-2, MTX-L)" }, { id: "plx", label: "PLX iMFD (SM-AFR)" }]
    readonly property var wbSources: [{ id: "ecu", label: "From the ECU (rear O2 input)" }, { id: "serial", label: "Wideband controller on a serial / USB port" }, { id: "op20", label: "OpenPort 2.0 wideband jack (Innovate)" }, { id: "none", label: "None" }]
    onTabChanged: syncMonitor()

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
        send({ cmd: "wbPorts" })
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
    function wbExternal() { return settings.wbSource === "serial" || settings.wbSource === "op20" }
    function wbLabel() { return settings.wbSource === "op20" ? "OpenPort 2.0 jack" : (settings.wbPort || "serial") + " · " + ({ aem: "AEM", innovate: "Innovate", plx: "PLX" })[settings.wbProto] }
    function wbAfrText() {
        var w = wbv
        if (!w.fresh) return "--"
        if (w.status !== 0) return w.status === 1 ? "warm" : w.status === 5 ? "air" : "err"
        return w.afr === null || w.afr === undefined ? "--" : Number(w.afr).toFixed(1)
    }
    function wbStatusText() {
        var w = wbv
        if (!wbExternal()) return ""
        if (w.state === "running" && w.fresh && w.status === 0) return "Reading: " + Number(w.afr).toFixed(2) + " AFR · lambda " + Number(w.lambda).toFixed(3)
        if (w.state === "running" && w.fresh && w.statusText) return "Controller: " + w.statusText
        return w.text || (w.state === "running" ? "Waiting for data…" : "Not running.")
    }
    function applyWb() {
        if (!coreAlive) return
        if (settings.wbSource === "serial") send({ cmd: "wbStart", source: "serial", port: settings.wbPort, proto: settings.wbProto })
        else if (settings.wbSource === "op20") send({ cmd: "wbStart", source: "op20", proto: "innovate" })
        else send({ cmd: "wbStop" })
    }
    function onWideband(msg) {
        wbv = msg
        if (msg.fresh && msg.status === 0 && msg.afr !== null) {
            var now = Date.now() / 1000
            whist.push({ t: now, v: { afr: msg.afr, lambda: msg.lambda } })
            while (whist.length && now - whist[0].t > 120) whist.shift()
        }
        wbTick++
    }
    function wbPortModel() {
        var l = wbPorts.slice()
        if (settings.wbPort && !l.some(function (p) { return p.port === settings.wbPort })) l.unshift({ port: settings.wbPort, label: settings.wbPort + " (not connected)" })
        return l
    }
    function afrText() {
        if (wbExternal()) return wbAfrText()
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
    // EvoScan channels
    function fmtVal(v) { return (v === undefined || v === null || !isFinite(v)) ? "--" : fmtLive(v) }
    function savedJson(s) { try { return JSON.parse(s) } catch (e) { return null } }
    function syncMonitor() {
        var on = tab === "logger"
        if (coreAlive && lmon !== (on ? 1 : 0)) { lmon = on ? 1 : 0; send({ cmd: "logMonitor", on: on }) }
    }
    function pushEvoHistory(v) {
        var now = Date.now() / 1000
        ehist.push({ t: now, v: v })
        while (ehist.length && now - ehist[0].t > 120) ehist.shift()
    }
    function evoDefaultFile() {
        var f = lc.found || []
        if (settings.modelId === 1) {
            for (var k = 0; k < f.length; k++) if (/EvoX Mode23 USA.xml$/i.test(f[k])) return f[k]
            for (var m = 0; m < f.length; m++) if (/EvoX Mode23/i.test(f[m])) return f[m]
            return ""
        }
        for (var i = 0; i < f.length; i++) if (/MUTII EFI\.xml$/i.test(f[i])) return f[i]
        for (var j = 0; j < f.length; j++) if (/MUTII/i.test(f[j])) return f[j]
        return ""
    }
    function onLogChannels(msg) {
        var first = !lcSeen
        lcSeen = true
        lc = msg
        if (first && !msg.files.length) {
            var saved = savedJson(settings.logFiles)
            var files = saved && saved.length ? saved : [evoDefaultFile()].filter(function (f) { return !!f })
            if (files.length) { send({ cmd: "logLoad", files: files }); return }
        }
        if (msg.items.length && !lcSelSent) {
            lcSelSent = true
            if (!msg.items.some(function (i) { return i.on })) {
                var refs = savedJson(settings.logSel) || msg.items.filter(function (i) { return i.def }).map(function (i) { return i.ref })
                if (refs.length) send({ cmd: "logSelect", refs: refs })
            }
        }
    }
    function setLogFiles(files) {
        var seen = {}
        files = files.filter(function (f) { if (!f || seen[f]) return false; seen[f] = true; return true })
        settings.logFiles = JSON.stringify(files)
        send({ cmd: "logLoad", files: files })
    }
    function setLogSel(refs) {
        settings.logSel = JSON.stringify(refs)
        var c = JSON.parse(JSON.stringify(lc))
        c.items.forEach(function (i) { i.on = refs.indexOf(i.ref) >= 0 })
        lc = c
        send({ cmd: "logSelect", refs: refs })
    }
    function toggleEvo(ref, on) {
        setLogSel(lc.items.filter(function (i) { return i.ref === ref ? on : i.on }).map(function (i) { return i.ref }))
    }
    function evoOnCount() { return lc.items.filter(function (i) { return i.on }).length }
    function lcFiltered() {
        var f = lcFilter.trim().toLowerCase()
        return lc.items.filter(function (i) { return !f || (i.name + " " + i.ref + " " + i.id).toLowerCase().indexOf(f) >= 0 })
    }
    function evoFileModel() {
        var l = (lc.found || []).slice()
        if (lc.files.length && l.indexOf(lc.files[0]) < 0) l.unshift(lc.files[0])
        return l.map(function (p) { return { label: baseName(p), path: p } })
    }
    function logHow() {
        var n = evoOnCount(), ready = !!lc.mutTable || (!!lc.evox && connected)
        if (!connected && !logger.recording) return "Connect to the ECU first."
        if (ready && n) return "Logs the " + n + " ticked EvoScan channel" + (n > 1 ? "s" : "") + " straight from ECU memory over DMA, to a CSV in EvoScan's format."
        if (lc.items.length) return ready ? "Tick EvoScan channels below. With none ticked, the live RAM values are logged." : "The MUT table is not available for this ROM, so the live RAM values are logged."
        return "Logs the live RAM values. Load an EvoScan file below to log any MUT channel."
    }
    function rateText() {
        var L = logger, hz = L.recording && L.mode === "evoscan" ? (L.hz || lhz) : lhz
        return hz ? hz.toFixed(1) + " samples/s" : (L.recording && L.mode === "ram" ? "live RAM rate" : "--")
    }
    function mutTableText() {
        if (lc.evox) return connected ? "Evo X: Mode23 channels are read by address over CAN · " + evoOnCount() + " of " + lc.items.length + " ticked" : "Evo X: Mode23 channels are read by address once connected."
        if (lc.mutTable) return "MUT table at 0x" + lc.mutTable + (lc.direct ? " · direct reads" : "") + " · " + evoOnCount() + " of " + lc.items.length + " ticked"
        return connected ? "MUT table not found for this ROM: EvoScan channels cannot be read." : "The ROM's MUT table is checked when you connect."
    }
    // Chart keys: "es:<LogReference>" for EvoScan channels, "ram:<n>" for the live RAM values
    function chartInfo(k) {
        if (k === "wb:afr") return wbExternal() ? { name: "Wideband AFR · " + wbLabel(), unit: "AFR", wb: true } : null
        if (k.indexOf("es:") === 0) {
            var ref = k.slice(3)
            for (var i = 0; i < lc.items.length; i++) if (lc.items[i].ref === ref) return { name: lc.items[i].name, unit: lc.items[i].unit, es: true, ref: ref }
            return null
        }
        var n = Number(k.slice(4))
        return mut[n] !== undefined ? { name: mut[n], unit: "", es: false, n: n } : null
    }
    function chartKeys() { return charts.filter(function (k) { return chartInfo(k) !== null }) }
    function chartValue(k) { var i = chartInfo(k); return !i ? "--" : i.wb ? wbAfrText() : i.es ? fmtVal(lv[i.ref]) : lastValue(i.n) }
    function toggleChart(k) {
        var a = charts.indexOf(k) >= 0 ? charts.filter(function (x) { return x !== k }) : charts.concat([k])
        charts = a
        settings.charts = JSON.stringify(a)
    }
    function drawChartKey(g, w, h, k) {
        var info = chartInfo(k)
        var now = Date.now() / 1000, span = 60
        g.clearRect(0, 0, w, h)
        g.strokeStyle = th.line; g.lineWidth = 1
        for (var i = 1; i < 4; i++) { var y = Math.round(h * i / 4) + 0.5; g.beginPath(); g.moveTo(0, y); g.lineTo(w, y); g.stroke() }
        if (!info) return
        var src = info.wb ? whist : info.es ? ehist : hist
        var get = info.wb ? function (v) { return v.afr } : info.es ? function (v) { return v[info.ref] } : function (v) { return v[info.n] }
        var pts = src.filter(function (p) { var x = get(p.v); return now - p.t <= span && x !== undefined && x !== null && isFinite(x) })
        if (!pts.length) return
        var lo = Infinity, hi = -Infinity
        for (var q = 0; q < pts.length; q++) { var x = get(pts[q].v); if (x < lo) lo = x; if (x > hi) hi = x }
        var rlo = lo, rhi = hi
        if (hi - lo < 1e-6) { hi += 1; lo -= 1 }
        var pad = (hi - lo) * 0.1; lo -= pad; hi += pad
        g.strokeStyle = th.amber; g.lineWidth = 1.5; g.beginPath()
        for (var r = 0; r < pts.length; r++) {
            var px = w - (now - pts[r].t) / span * w, py = h - (get(pts[r].v) - lo) / (hi - lo) * h
            if (r) g.lineTo(px, py); else g.moveTo(px, py)
        }
        g.stroke()
        g.fillStyle = th.dim; g.font = "11px Consolas"
        g.fillText("max " + fmtLive(rhi), 6, 14); g.fillText("min " + fmtLive(rlo), 6, h - 6)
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
            send({ cmd: "logFiles" })
            send({ cmd: "wbPorts" })
            applyWb()
            lmon = -1
            syncMonitor()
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
        case "logChannels":
            onLogChannels(msg)
            break
        case "wideband":
            onWideband(msg)
            break
        case "wbPorts":
            wbPorts = msg.items || []
            wbOp20 = !!msg.op20
            break
        case "logValues":
            lv = msg.v || ({})
            lhz = msg.hz || 0
            pushEvoHistory(lv)
            lvTick++
            break
        }
    }

    Component.onCompleted: {
        tab = settings.tab
        try { openMaps = JSON.parse(settings.openMaps) } catch (e) { openMaps = [] }
        try { chartSel = JSON.parse(settings.chartSel) } catch (e2) { chartSel = [] }
        try { charts = JSON.parse(settings.charts) } catch (e3) { charts = [] }
        addLog("info", "Starting the livemap engine…")
        core.start()
    }

    // Small controls (Btn, Combo, Card, ...) live in their own .qml files next to this one.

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
                    visible: app.wbIndex() >= 0 || app.wbExternal()
                    radius: 8; color: th.panel2; border.color: th.line
                    implicitHeight: 34; implicitWidth: afrRow.implicitWidth + 24
                    Row {
                        id: afrRow; anchors.centerIn: parent; spacing: 6
                        Text { text: app.wbExternal() ? "AFR · " + app.wbLabel() : "AFR · ECU wideband"; color: th.dim; font.pixelSize: 11; anchors.baseline: afrVal.baseline }
                        Text { id: afrVal; text: (app.liveTick, app.wbTick, app.afrText()); color: th.amber; font.family: th.mono; font.pixelSize: 18; font.bold: true }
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
            contentHeight: 0
            // Follows the content height through a change handler (not a binding), so wrapping text in a layout cannot cause a binding loop
            function fit() { contentHeight = cRow.implicitHeight + 56 }
            Connections { target: cRow; function onImplicitHeightChanged() { Qt.callLater(connectPage.fit) } }
            Component.onCompleted: Qt.callLater(connectPage.fit)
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
                            Text { text: settings.wbSource === "ecu" ? "Controller" : settings.wbSource === "serial" ? "Protocol" : ""; color: th.dim }
                            Combo {
                                Layout.fillWidth: true
                                model: app.wbSources; textRole: "label"
                                currentIndex: { for (var i = 0; i < app.wbSources.length; i++) if (app.wbSources[i].id === settings.wbSource) return i; return 0 }
                                onActivated: { settings.wbSource = app.wbSources[index].id; if (settings.wbSource === "serial") app.send({ cmd: "wbPorts" }); app.applyWb() }
                            }
                            Combo {
                                Layout.fillWidth: true
                                visible: settings.wbSource === "ecu"
                                model: app.wbPresets; textRole: "label"
                                currentIndex: { for (var i = 0; i < app.wbPresets.length; i++) if (app.wbPresets[i].id === settings.wbPreset) return i; return 0 }
                                onActivated: settings.wbPreset = app.wbPresets[index].id
                            }
                            Combo {
                                Layout.fillWidth: true
                                visible: settings.wbSource === "serial"
                                model: app.wbProtos; textRole: "label"
                                currentIndex: { for (var i = 0; i < app.wbProtos.length; i++) if (app.wbProtos[i].id === settings.wbProto) return i; return 0 }
                                onActivated: { settings.wbProto = app.wbProtos[index].id; app.applyWb() }
                            }
                            Item { visible: settings.wbSource === "op20" || settings.wbSource === "none"; Layout.fillWidth: true }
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
                        RowLayout {
                            visible: settings.wbSource === "serial"
                            Layout.fillWidth: true; spacing: 8
                            Text { text: "Port"; color: th.dim }
                            Combo {
                                Layout.fillWidth: true
                                model: app.wbPortModel().length ? app.wbPortModel() : [{ port: "", label: "No serial ports found" }]
                                textRole: "label"
                                currentIndex: { var l = app.wbPortModel(); for (var i = 0; i < l.length; i++) if (l[i].port === settings.wbPort) return i; return -1 }
                                displayText: currentIndex < 0 ? (app.wbPortModel().length ? "Choose the port…" : "No serial ports found") : currentText
                                onActivated: { var l = app.wbPortModel(); if (l.length) { settings.wbPort = l[index].port; app.applyWb() } }
                            }
                            Btn { text: "Refresh"; onClicked: app.send({ cmd: "wbPorts" }) }
                        }
                        Hint {
                            visible: app.wbExternal(); Layout.fillWidth: true
                            text: (app.wbTick, app.wbStatusText())
                            color: (app.wbv.state === "error" || app.wbv.state === "nodata") ? th.red : (app.wbv.state === "running" && app.wbv.fresh ? th.green : th.dim)
                        }
                        Hint {
                            Layout.fillWidth: true
                            text: settings.wbSource === "ecu" ? "Reads the wideband wired to the ECU's rear O2 input (the O2Sensor2 live value). It starts and stops with the ECU connection."
                                : settings.wbSource === "serial" ? "Read by this app, logged as its own AFR column, like EvoScan's serial wideband. AEM: the gauge's blue serial wire (9600 baud). Innovate: the MTS serial out (19200). PLX: needs PLX's own USB cable (its 3.3 V signal is not RS-232)."
                                : settings.wbSource === "op20" ? "Innovate MTS controllers (LC-1, LC-2, MTX-L) plugged into the OpenPort 2.0's 2.5 mm jack. Choose the OpenPort 2.0 as the adapter in step 1. " + (app.wbOp20 ? "An OpenPort 2.0 is selected." : "The selected adapter is not an OpenPort 2.0 (the OpenPort 1.3 has no jack).")
                                : "No wideband. Logs and the AFR readout leave it out."
                        }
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
                    id: scroll1
                    anchors.fill: parent; anchors.margins: 16
                    clip: true; contentHeight: 0
                    // Follows the content height through a change handler (not a binding), so wrapping text in a layout cannot cause a binding loop
                    function fit() { contentHeight = sideCol.implicitHeight }
                    Connections { target: sideCol; function onImplicitHeightChanged() { Qt.callLater(scroll1.fit) } }
                    Component.onCompleted: Qt.callLater(scroll1.fit)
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
                Layout.preferredWidth: 380; Layout.fillHeight: true
                color: th.side
                Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: th.line }
                Flickable {
                    id: scroll2
                    anchors.fill: parent; anchors.margins: 16
                    clip: true; contentHeight: 0
                    ScrollBar.vertical: ScrollBar {}
                    // Follows the content height through a change handler (not a binding), so wrapping text in a layout cannot cause a binding loop
                    function fit() { contentHeight = lgCol.implicitHeight }
                    Connections { target: lgCol; function onImplicitHeightChanged() { Qt.callLater(scroll2.fit) } }
                    Component.onCompleted: Qt.callLater(scroll2.fit)
                    ColumnLayout {
                        id: lgCol
                        width: parent.width - 10; spacing: 16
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
                            Hint { Layout.fillWidth: true; text: app.logHow() }
                            RowLayout { Layout.fillWidth: true; Text { text: "Time"; color: th.dim } Item { Layout.fillWidth: true } Text { text: app.fmtDur(app.logger.seconds); color: th.text; font.family: th.mono; font.bold: true } }
                            RowLayout { Layout.fillWidth: true; Text { text: "Rows"; color: th.dim } Item { Layout.fillWidth: true } Text { text: String(app.logger.rows); color: th.text; font.family: th.mono; font.bold: true } }
                            RowLayout { visible: app.wbExternal(); Layout.fillWidth: true; Text { text: "Wideband"; color: th.dim } Item { Layout.fillWidth: true } Text { text: app.wbv.state === "running" ? "logged as WideBandAF" : "not running"; color: th.text; font.family: th.mono; font.bold: true } }
                            RowLayout { Layout.fillWidth: true; Text { text: "Rate"; color: th.dim } Item { Layout.fillWidth: true } Text { text: (app.lvTick, app.logger, app.rateText()); color: th.text; font.family: th.mono; font.bold: true } }
                            Text { text: "File"; color: th.dim }
                            Text { Layout.fillWidth: true; text: app.logger.path || "Documents\\Evo Live Map\\Logs"; color: th.soft; font.family: th.mono; font.pixelSize: 11; wrapMode: Text.WrapAnywhere }
                            Btn {
                                text: "Show in folder"; enabled: !!app.logger.path
                                onClicked: { var p = String(app.logger.path).replace(/\\/g, "/"); Qt.openUrlExternally("file:///" + p.slice(0, p.lastIndexOf("/"))) }
                            }
                        }
                        Card {
                            Layout.fillWidth: true
                            Head { text: "EvoScan channels" }
                            Text { text: "EvoScan file"; color: th.dim }
                            Combo {
                                Layout.fillWidth: true
                                enabled: !app.logger.recording && app.evoFileModel().length > 0
                                model: app.evoFileModel().length ? app.evoFileModel() : [{ label: "No EvoScan DataSettings folder found", path: "" }]
                                textRole: "label"
                                currentIndex: app.lc.files.length ? app.evoFileModel().map(function (m) { return m.path }).indexOf(app.lc.files[0]) : -1
                                displayText: currentIndex < 0 ? (app.evoFileModel().length ? "Choose a file…" : "No EvoScan DataSettings folder found") : currentText
                                onActivated: { var m = app.evoFileModel(); if (m.length) app.setLogFiles([m[index].path].concat(app.lc.files.slice(1))) }
                            }
                            RowLayout {
                                spacing: 8
                                Btn { text: "Browse…"; enabled: !app.logger.recording; onClicked: { evoDialog.adding = false; evoDialog.open() } }
                                Btn { text: "Add file…"; enabled: !app.logger.recording; ToolTip.visible: hovered; ToolTip.text: "Add items from another file, for example your FreeFuel MUT items"; onClicked: { evoDialog.adding = true; evoDialog.open() } }
                            }
                            Flow {
                                Layout.fillWidth: true; spacing: 6
                                visible: app.lc.files.length > 0
                                Repeater {
                                    model: app.lc.files
                                    Rectangle {
                                        implicitWidth: chipRow.implicitWidth + 16; implicitHeight: 26; radius: 13
                                        color: th.panel2; border.color: th.line2
                                        Row {
                                            id: chipRow
                                            anchors.centerIn: parent; spacing: 4
                                            Text { text: app.baseName(modelData); color: th.text; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                                            IconBtn {
                                                glyph: "✕"; implicitWidth: 20; implicitHeight: 20; enabled: !app.logger.recording
                                                onClicked: { var i = index; app.setLogFiles(app.lc.files.filter(function (f, j) { return j !== i })) }
                                            }
                                        }
                                    }
                                }
                            }
                            Hint { Layout.fillWidth: true; text: app.mutTableText() }
                            Hint {
                                visible: app.lc.skipped.length > 0; Layout.fillWidth: true
                                text: "Not read from ECU memory: " + app.lc.skipped.slice(0, 6).join(", ") + (app.lc.skipped.length > 6 ? " and " + (app.lc.skipped.length - 6) + " more" : "") + "."
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 6
                                Field { Layout.fillWidth: true; placeholderText: "Filter channels"; text: app.lcFilter; onTextChanged: app.lcFilter = text }
                                Btn { text: "Defaults"; enabled: !app.logger.recording; implicitHeight: 30; font.pixelSize: 12; onClicked: app.setLogSel(app.lc.items.filter(function (i) { return i.def }).map(function (i) { return i.ref })) }
                                Btn { text: "None"; enabled: !app.logger.recording; implicitHeight: 30; font.pixelSize: 12; onClicked: app.setLogSel([]) }
                            }
                            Hint {
                                visible: !app.lcFiltered().length; Layout.fillWidth: true
                                text: !app.lc.items.length ? (app.lc.files.length ? "No MUT channels in these files." : "Choose an EvoScan file above.") : "No channel matches the filter."
                            }
                            Repeater {
                                model: app.lcFiltered()
                                Rectangle {
                                    id: evRow
                                    property var it: modelData
                                    property string key: "es:" + it.ref
                                    property bool charted: app.charts.indexOf(key) >= 0
                                    Layout.fillWidth: true; height: 32; radius: 6; color: th.panel2
                                    opacity: it.ok === false ? 0.55 : 1
                                    ToolTip.visible: evHover.containsMouse; ToolTip.delay: 600
                                    ToolTip.text: it.name + " · MUT " + it.id + (it.addr ? " → " + it.addr : "") + (it.eval ? " · " + it.eval : "")
                                    MouseArea { id: evHover; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 4; spacing: 6
                                        Check {
                                            Layout.fillWidth: true; text: evRow.it.name
                                            enabled: !app.logger.recording
                                            checked: evRow.it.on
                                            onToggled: app.toggleEvo(evRow.it.ref, checked)
                                        }
                                        Text { text: evRow.it.id; color: th.faint; font.family: th.mono; font.pixelSize: 11 }
                                        Text { text: (app.lvTick, app.fmtVal(app.lv[evRow.it.ref])); color: th.teal; font.family: th.mono; font.pixelSize: 12; Layout.preferredWidth: 52; horizontalAlignment: Text.AlignRight }
                                        Text { text: evRow.it.unit; color: th.faint; font.pixelSize: 11; Layout.preferredWidth: 34; elide: Text.ElideRight }
                                        Rectangle {
                                            width: 26; height: 26; radius: 6
                                            color: evRow.charted ? th.amberBg : th.panel; border.color: evRow.charted ? "#B7791F" : th.line
                                            Text { anchors.centerIn: parent; text: "∿"; color: evRow.charted ? th.amber : th.soft; font.pixelSize: 15 }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: app.toggleChart(evRow.key) }
                                        }
                                    }
                                }
                            }
                        }
                        ColumnLayout {
                            visible: app.wbExternal()
                            Layout.fillWidth: true; spacing: 2
                            Sect { text: "Wideband"; bottomPadding: 6 }
                            Rectangle {
                                id: wbItem
                                property bool charted: app.charts.indexOf("wb:afr") >= 0
                                Layout.fillWidth: true; height: 32; radius: 6; color: th.panel2
                                RowLayout {
                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 4; spacing: 6
                                    Text { Layout.fillWidth: true; text: "AFR · " + app.wbLabel(); color: th.text; elide: Text.ElideRight }
                                    Text { text: (app.wbTick, app.wbAfrText()); color: th.teal; font.family: th.mono; font.pixelSize: 12 }
                                    Rectangle {
                                        width: 26; height: 26; radius: 6
                                        color: wbItem.charted ? th.amberBg : th.panel; border.color: wbItem.charted ? "#B7791F" : th.line
                                        Text { anchors.centerIn: parent; text: "∿"; color: wbItem.charted ? th.amber : th.soft; font.pixelSize: 15 }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: app.toggleChart("wb:afr") }
                                    }
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            Sect { text: "Live RAM values"; bottomPadding: 6 }
                            Hint { visible: !app.mutList().length; Layout.fillWidth: true; text: "These come from the definition file once connected." }
                            Repeater {
                                model: app.mutList()
                                Rectangle {
                                    id: chItem
                                    property int n: modelData.n
                                    property string key: "ram:" + n
                                    property bool charted: app.charts.indexOf(key) >= 0
                                    Layout.fillWidth: true; height: 32; radius: 6; color: th.panel2
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 4; spacing: 6
                                        Text { Layout.fillWidth: true; text: modelData.name; color: th.text; elide: Text.ElideRight }
                                        Text { text: (app.liveTick, app.lastValue(chItem.n)); color: th.teal; font.family: th.mono; font.pixelSize: 12 }
                                        Rectangle {
                                            width: 26; height: 26; radius: 6
                                            color: chItem.charted ? th.amberBg : th.panel; border.color: chItem.charted ? "#B7791F" : th.line
                                            Text { anchors.centerIn: parent; text: "∿"; color: chItem.charted ? th.amber : th.soft; font.pixelSize: 15 }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: app.toggleChart(chItem.key) }
                                        }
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
                    anchors.centerIn: parent; visible: !app.chartKeys().length; color: th.dim
                    text: app.connected ? "Click the chart button next to a channel to chart it here." : "Connect to the ECU to see live values."
                }
                Flickable {
                    id: chartFlick
                    anchors.fill: parent; anchors.margins: 12
                    clip: true; contentHeight: 0
                    // Follows the content height through a change handler (not a binding), so wrapping text in a layout cannot cause a binding loop
                    function fit() { contentHeight = chartGrid.implicitHeight }
                    Connections { target: chartGrid; function onImplicitHeightChanged() { Qt.callLater(chartFlick.fit) } }
                    Component.onCompleted: Qt.callLater(chartFlick.fit)
                    ScrollBar.vertical: ScrollBar {}
                    GridLayout {
                        id: chartGrid
                        width: chartFlick.width
                        columns: Math.max(1, Math.floor(chartFlick.width / 420))
                        rowSpacing: 12; columnSpacing: 12
                        Repeater {
                            model: app.chartKeys()
                            Rectangle {
                                id: chartCard
                                property string key: modelData
                                property var info: app.chartInfo(key)
                                Layout.fillWidth: true
                                implicitHeight: 196
                                color: th.panel; radius: 10; border.color: th.line
                                ColumnLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 6
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { text: chartCard.info ? chartCard.info.name : ""; color: th.text; font.bold: true; elide: Text.ElideRight; Layout.fillWidth: true }
                                        Text { text: (app.liveTick, app.lvTick, app.wbTick, app.chartValue(chartCard.key)); color: th.amber; font.family: th.mono; font.pixelSize: 18 }
                                        Text { text: chartCard.info ? chartCard.info.unit : ""; color: th.faint; font.pixelSize: 11 }
                                    }
                                    Canvas {
                                        id: cv
                                        Layout.fillWidth: true; Layout.fillHeight: true
                                        onPaint: app.drawChartKey(getContext("2d"), width, height, chartCard.key)
                                        Connections {
                                            target: app; enabled: app.tab === "logger"
                                            function onLiveTickChanged() { if (chartCard.key.indexOf("ram:") === 0) cv.requestPaint() }
                                            function onLvTickChanged() { if (chartCard.key.indexOf("es:") === 0) cv.requestPaint() }
                                            function onWbTickChanged() { if (chartCard.key === "wb:afr") cv.requestPaint() }
                                        }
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
            contentHeight: 0
            // Follows the content height through a change handler (not a binding), so wrapping text in a layout cannot cause a binding loop
            function fit() { contentHeight = pRow.implicitHeight + 56 }
            Connections { target: pRow; function onImplicitHeightChanged() { Qt.callLater(patcherPage.fit) } }
            Component.onCompleted: Qt.callLater(patcherPage.fit)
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
                    Card {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        Head { text: "How patches work" }
                        Hint {
                            Layout.fillWidth: true; color: th.soft; textFormat: Text.StyledText
                            text: "A patch swaps a run of bytes in the ROM <b>file</b> between two known versions: the original bytes and the patched bytes. Nothing is sent to the car: flash the saved .bin with ECUFlash afterwards."
                        }
                        Sect { text: "In the definition XML" }
                        Hint {
                            Layout.fillWidth: true; color: th.soft
                            text: "Each patch is two parts: a bloblist scaling holding both versions, and a table saying where they go. It can be its own small XML, or part of a full ECUFlash definition (only bloblist tables appear here)."
                        }
                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: pcode1.implicitHeight + 20
                            color: "#0A0D11"; radius: 8; border.color: th.line; clip: true
                            Text {
                                id: pcode1
                                x: 10; y: 10; textFormat: Text.PlainText
                                color: th.soft; font.family: th.mono; font.pixelSize: 12
                                text: '<scaling name="MyPatch" storagetype="bloblist">\n  <data name="Original" value="2F86 6F22 7FFC"/>\n  <data name="Patched"  value="D001 402B 0009"/>\n</scaling>\n\n<table name="My patch" category="Patches"\n       address="4C000" scaling="MyPatch"/>'
                            }
                        }
                        Hint {
                            Layout.fillWidth: true; color: th.soft; textFormat: Text.StyledText
                            text: "• <font color='#F5A524'>address</font> is the offset in the ROM file, in hex without 0x (as in ECUFlash).<br>" +
                                  "• <font color='#F5A524'>Original</font> and <font color='#F5A524'>Patched</font> are hex bytes, the same length. Spaces are ignored.<br>" +
                                  "• The table's <font color='#F5A524'>scaling</font> must match the scaling's <font color='#F5A524'>name</font>.<br>" +
                                  "• <font color='#F5A524'>category</font> groups patches in the list.<br>" +
                                  "• ECUFlash-style names work too: Stock/Patched, Off/On, Disabled/Enabled."
                        }
                        Sect { text: "Example: a one-byte switch" }
                        Rectangle {
                            Layout.fillWidth: true; implicitHeight: pcode2.implicitHeight + 20
                            color: "#0A0D11"; radius: 8; border.color: th.line; clip: true
                            Text {
                                id: pcode2
                                x: 10; y: 10; textFormat: Text.PlainText
                                color: th.soft; font.family: th.mono; font.pixelSize: 12
                                text: '<scaling name="OffOn" storagetype="bloblist">\n  <data name="Off" value="00"/>\n  <data name="On"  value="01"/>\n</scaling>\n<table name="Feature enable" category="Options"\n       address="3F0B0" scaling="OffOn"/>'
                            }
                        }
                        Hint { Layout.fillWidth: true; text: "Example addresses and bytes only. Use the ones from the patch author." }
                        Sect { text: "What the status means" }
                        Hint {
                            Layout.fillWidth: true; color: th.soft; textFormat: Text.StyledText
                            text: "• <b>Not patched</b>: the ROM has the original bytes. Apply is safe.<br>" +
                                  "• <b>Patched</b>: the ROM already has the patched bytes. Undo restores the originals.<br>" +
                                  "• <b>Matches neither</b>: something else is there: a different ROM version, or another patch got there first. Check before using Apply anyway.<br>" +
                                  "• <b>Outside this ROM</b>: the address is past the end of the file, usually the wrong XML for this ROM."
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
        id: evoDialog
        property bool adding: false
        title: "Choose an EvoScan data file"
        nameFilters: ["EvoScan files (*.xml)"]
        onAccepted: {
            var p = app.urlToPath(fileUrl).replace(/\//g, "\\")
            app.setLogFiles(adding ? app.lc.files.concat([p]) : [p].concat(app.lc.files.slice(1)))
        }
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
