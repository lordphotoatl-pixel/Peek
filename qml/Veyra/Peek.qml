// Peek: the Shenaniganz capture card viewer, on the Veyra engine.
// Copyright (c) 2026 Tony Love Curd (Shenaniganz). GPL-3.0-only, see LICENSE.
// Based on Veyra (c) 2026 Likely7 and Veyra contributors: https://github.com/Likely7/Veyra-NRVideo
//
// Same layout as the original Peek: settings on the left, buttons along the bottom,
// both hiding while you play. DLSS is on by default where the card has it; off is plain passthrough.
// Panels carry videoCover so main.cpp cuts them out of the native video window.
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtCore

Window {
    id: root
    width: 1280; height: 720
    minimumWidth: 640; minimumHeight: 560
    Binding on x { when: root.helper; value: -30000 }   // a helper never shows, not even for a moment
    visible: true
    color: "black"
    title: helper ? "Peek for Hooligan|" + helperState : "Peek"
    flags: helper ? Qt.Tool | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
                  : Qt.Window | (floating ? Qt.WindowStaysOnTopHint : 0)

    // Hooligan, the live stream program, starts Peek like this to get DLSS and 120 FPS on its
    // card: Peek.exe --for-hooligan --card=NAME --dlss=1 --boost=1. Peek then stays out of sight
    // and silent, and hands the finished picture over through the virtual camera's shared memory.
    // Hooligan reads the window title to know how it is going, and closes the window to stop it.
    readonly property var words: Qt.application.arguments
    readonly property bool helper: words.indexOf("--for-hooligan") >= 0
    function word(name) {
        for (const a of words) if (String(a).startsWith("--" + name + "=")) return String(a).slice(name.length + 3)
        return ""
    }
    readonly property bool wantDlss: helper ? word("dlss") === "1" : saved.dlss
    readonly property bool wantBoost: helper ? word("boost") === "1" : saved.boost
    readonly property string helperState: [
        live ? "live" : veyra.openingSource ? "opening" : "waiting",
        "dlss=" + (dlssOn ? "on" : dlssInfo.available === true ? "off" : "no"),
        "boost=" + (boostOn ? "on" : boostInfo.available === true ? "off" : "no"),
        "in=" + Math.round(veyra.captureFps), "out=" + (veyra.submitFpsKnown ? Math.round(veyra.submitFps) : 0),
        "camera=" + (veyra.virtualCameraEnabled ? "on" : "off"), message].join("|")

    // Read by main.cpp.
    readonly property real filmAspect: 0
    readonly property bool cinema: false
    readonly property bool screenSized: visibility === Window.FullScreen
    readonly property bool fullscreenCursorHidden: screenSized && !side.visible && !bar.visible

    readonly property color accent: "#39d353"
    readonly property color ink: "#eef0f4"
    readonly property color darkInk: "#06130c"
    property bool floating: false
    property int tab: 0
    property bool stats: false
    readonly property bool recording: veyra.recording
    readonly property string recTime: clock((veyra.recordingState || {}).seconds || 0)
    property bool panelsOff: false
    property bool graceOver: false
    property bool nearLeft: false
    property bool nearBottom: false
    property string message: ""
    readonly property bool live: veyra.hasSource
    readonly property bool dlssOn: veyra.srEnabled
    readonly property var dlssInfo: (veyra.effectCapabilities || {})["sr0"] || ({})

    function find(list, id) {
        for (const o of (list || [])) if (String(o.id) === String(id)) return o.label
        return ""
    }
    // The original started on the biggest size up to 1080p at its highest rate.
    function pickDefaults() {
        if (!veyra.captureDeviceId && veyra.captureDevices.length) {
            const real = veyra.captureDevices.filter(d => !d.virtual)
            const names = ["capture", "hdmi", "usb video", "cam link", "elgato", "avermedia", "acer"]
            const named = helper ? real.find(d => d.label.includes(word("card"))) : null
            if (helper && !named) return
            const hit = named || real.find(d => names.some(w => d.label.toLowerCase().includes(w)))
            veyra.captureDeviceId = (hit || real[0] || veyra.captureDevices[0]).id
            return
        }
        if (veyra.captureQueryBusy) return
        if (!veyra.captureResolutionId) {
            let best = null, bestArea = 0
            for (const o of veyra.captureResolutionOptions) {
                const m = /^(\d+)x(\d+)$/.exec(String(o.id))
                if (!m || Number(m[2]) > 1080) continue
                const area = Number(m[1]) * Number(m[2])
                if (area > bestArea) { bestArea = area; best = o.id }
            }
            if (!best) return
            veyra.captureResolutionId = best
            const rate = veyra.captureFrameRateOptions.find(o => parseFloat(o.label) > 0)   // fastest first
            if (rate) veyra.captureFrameRateId = rate.id
        }
        // The engine will not start without a pixel format, and forgets it on every size or
        // rate change. Raw ones first: nothing to decode, so the least delay.
        if (veyra.capturePixelId) return
        const rank = o => {
            const k = ["nv12", "yuy2", "uyvy", "yv12", "i420", "rgb", "mjp"].findIndex(w => String(o.label).toLowerCase().includes(w))
            return k < 0 ? 9 : k
        }
        const open = veyra.capturePixelOptions.filter(o => !o.disabled)
        if (open.length) veyra.capturePixelId = open.reduce((a, b) => rank(b) < rank(a) ? b : a).id
    }
    function start() {
        panelsOff = false; message = ""
        if (veyra.captureQueryBusy) { message = "Still reading your capture card. Try again in a second."; return }
        if (!veyra.captureDevices.length) { message = "No capture card found. Plug it in, then press Start."; veyra.refreshCaptureDevices(); return }
        if (live) veyra.stopPlayback()
        if (veyra.startCaptureSession()) { graceOver = false; grace.restart() }
    }
    function clock(t) { const n = Math.floor(t); return Math.floor(n / 60) + ":" + String(n % 60).padStart(2, "0") }
    function toggleRecord() {
        if (recording) { veyra.stopRecording(); return }   // the engine reports where it was saved
        if (!live) { note.show("Press Start first, then Record."); return }
        if (veyra.startRecording()) note.show("Recording")
    }
    // Color costs nothing until it is used: at zero the engine drops the whole step.
    function setColor(key, value) {
        veyra.setColourParameter(key, value)
        const used = veyra.colorExposure !== 0 || veyra.colorContrast !== 0 || veyra.colorSaturation !== 0
        if (veyra.colorEnabled !== used) veyra.colorEnabled = used
    }
    function setLook(e, c, v) { setColor("exposure", e); setColor("contrast", c); setColor("saturation", v) }
    function stop() { if (recording) veyra.stopRecording(); veyra.stopPlayback(); message = "Press Start to begin." }
    function restart() { if (live) start() }
    // Off means every effect is off, so the card's own picture reaches the screen.
    function plainPicture() {
        if (veyra.srEnabled) veyra.srEnabled = false
        if (veyra.nrEnabled) veyra.nrEnabled = false
        if (veyra.fgEnabled) veyra.fgEnabled = false
    }
    Settings { id: saved; category: "Peek"; property bool dlss: true; property bool boost: false }
    // On by default on RTX cards, and it remembers the last choice. One try only: when DLSS
    // cannot run, the engine switches it back off, and asking again would never end.
    property bool dlssTried: false
    function applyDlss() {
        if (dlssTried || !wantDlss || dlssInfo.available !== true) return
        dlssTried = true
        veyra.videoSrQuality = 0            // 0 = DLSS
        veyra.srTargetFollowDisplay = true  // upscale to the screen Peek is on
        veyra.srEnabled = true
    }
    function toggleDlss() {
        if (dlssOn) { saved.dlss = false; veyra.srEnabled = false; note.show("DLSS off"); return }
        if (dlssInfo.available !== true) { note.show("DLSS needs an NVIDIA RTX card and its DLSS file."); return }
        saved.dlss = true; dlssTried = false
        applyDlss()
        note.show(veyra.srEnabled ? "DLSS on" : "DLSS could not start")
    }
    // DLSS Frame Generation: one made-up frame between every two real ones. Off by default,
    // because a frame has to wait for the next one, which adds a little delay.
    readonly property var boostInfo: (veyra.effectCapabilities || {}).dlss || ({ available: false })
    readonly property bool boostOn: veyra.fgEnabled
    readonly property string boostName: {
        const o = veyra.captureFrameRateOptions.find(x => x.id === veyra.captureFrameRateId)
        return 2 * Math.round(o && parseFloat(o.label) || 60) + " FPS"
    }
    property bool boostTried: false
    function applyBoost() {
        if (boostTried || !wantBoost || boostInfo.available !== true) return
        boostTried = true
        veyra.fgBackendName = "dlss"
        veyra.fgMultiplier = 2
    }
    function toggleBoost() {
        if (boostOn) { saved.boost = false; veyra.fgEnabled = false; note.show("Boost off"); return }
        if (boostInfo.available !== true) { note.show("Boost needs an NVIDIA RTX 40 or 50 card."); return }
        saved.boost = true; boostTried = false
        applyBoost()
        note.show(veyra.fgEnabled ? "Boost on: " + boostName : "Boost could not start")
    }
    function full() { visibility = screenSized ? Window.Windowed : Window.FullScreen }
    function toggleFloat() {
        if (screenSized) visibility = Window.Windowed
        floating = !floating
        if (floating) { width = 640; height = 560 }
    }
    function hidePanels() { panelsOff = true; graceOver = true }

    onVisibilityChanged: () => veyra.setPresentationFullscreen(root.visibility === Window.FullScreen)
    Component.onCompleted: {
        plainPicture(); applyDlss(); applyBoost()
        veyra.refreshCaptureDevices(); veyra.refreshAudioDevices()
    }
    Timer {   // Hooligan's helper starts by itself, and again when the card was gone for a moment
        interval: 400; repeat: true; running: root.helper
        onTriggered: {
            if (!veyra.muted) veyra.muted = true
            if (!veyra.virtualCameraEnabled) { veyra.setPreference("virtualCameraFps", root.wantBoost ? 120 : 60); veyra.setVirtualCameraEnabled(true) }
            if (root.live || veyra.openingSource || veyra.captureQueryBusy) return
            if (!veyra.captureDeviceId) { veyra.refreshCaptureDevices(); return }
            if (!veyra.capturePixelId) { root.pickDefaults(); return }
            const none = veyra.captureAudioInputs[0]   // Hooligan brings the sound in itself
            if (none && String(veyra.captureAudioChoice) !== String(none.id)) veyra.captureAudioChoice = none.id
            root.start()
        }
    }
    onClosing: if (helper) veyra.uninstallVirtualCamera()   // leave no extra camera behind in other programs
    Timer { id: grace; interval: 2500; onTriggered: root.graceOver = true }
    Connections {
        target: veyra
        function onCaptureChanged() { root.pickDefaults() }
        function onEffectCapabilitiesChanged() { if (!root.dlssOn) root.applyDlss(); if (!root.boostOn) root.applyBoost() }   // the card is read a moment after start
        function onWarningNotice(text) { note.show(text) }
        function onNotice(text, isError) { if (isError && !root.live) root.message = text; else note.show(text) }
    }

    Item { id: videoHost; objectName: "videoHost"; anchors.fill: parent; visible: false }

    // The eyes, shown whenever nothing is playing.
    Rectangle {
        anchors.fill: parent; color: "#09090a"; visible: !root.live
        Item {
            id: eyes
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: side.visible ? 126 : 0
            anchors.verticalCenterOffset: -40
            width: 256; height: 136
            property real squash: 1
            Timer { interval: 4000; running: root.live === false; repeat: true; onTriggered: blink.restart() }
            SequentialAnimation {
                id: blink
                NumberAnimation { target: eyes; property: "squash"; to: 0.1; duration: 70 }
                NumberAnimation { target: eyes; property: "squash"; to: 1; duration: 70 }
            }
            Repeater {
                model: 2
                Item {
                    required property int index
                    readonly property real a: Math.atan2(pointer.py - (eyes.y + 68), pointer.px - (eyes.x + x + 58))
                    x: index * 140; anchors.verticalCenter: parent.verticalCenter
                    width: 116; height: 136 * eyes.squash
                    Canvas {   // drawn, because a stretched Rectangle has rough edges in the software renderer
                        anchors.fill: parent
                        onHeightChanged: requestPaint()
                        onPaint: {
                            const c = getContext("2d")
                            c.reset(); c.fillStyle = "white"; c.beginPath(); c.ellipse(0, 0, width, height); c.fill()
                        }
                    }
                    Rectangle {
                        width: 60; height: 60 * eyes.squash; radius: 30; color: root.accent
                        x: 58 + 22 * Math.cos(parent.a) - 30
                        y: parent.height / 2 + 28 * eyes.squash * Math.sin(parent.a) - height / 2
                        Rectangle { anchors.centerIn: parent; width: 48; height: 48 * eyes.squash; radius: 24; color: "black" }
                        Rectangle { x: 31; y: 14 * eyes.squash; width: 14; height: 14 * eyes.squash; radius: 7; color: "white" }
                    }
                }
            }
        }
        Text {
            anchors.top: eyes.bottom; anchors.topMargin: 32
            anchors.horizontalCenter: eyes.horizontalCenter
            width: Math.min(520, parent.width - (side.visible ? 280 : 40))
            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
            color: "white"; font.family: "Segoe UI"; font.pixelSize: 16
            text: root.message || (veyra.openingSource ? "Starting your capture card…" : "Plug in your capture card, then press Start.")
        }
    }

    HoverHandler {
        id: pointer
        property real px: point.position.x
        property real py: point.position.y
        // Wider once a panel is up, so it does not flicker at its own edge.
        function track() {
            root.nearLeft = hovered && point.position.x < (root.nearLeft ? 260 : 30)
            root.nearBottom = hovered && point.position.y > root.height - (root.nearBottom ? 90 : 30)
        }
        onPointChanged: track()
        onHoveredChanged: track()
    }
    TapHandler { onDoubleTapped: root.full() }

    component Label12: Text { color: root.ink; font.family: "Segoe UI"; font.pixelSize: 12; Layout.fillWidth: true; elide: Text.ElideRight }
    component PeekButton: Button {
        id: b
        property bool go: false
        implicitHeight: 31; leftPadding: 13; rightPadding: 13
        focusPolicy: Qt.NoFocus
        background: Rectangle {
            radius: 11; color: b.go || b.hovered ? root.accent : Qt.rgba(1, 1, 1, 0.063)
            border.width: 1; border.color: b.go ? root.accent : Qt.rgba(1, 1, 1, 0.08)
        }
        contentItem: Text {
            text: b.text; color: b.go || b.hovered ? root.darkInk : root.ink
            font.family: "Segoe UI"; font.pixelSize: 12; font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        }
    }
    component PeekSelect: PeekButton {
        id: sel
        property var options: []
        property string current: ""
        signal picked(var id)
        Layout.fillWidth: true
        text: root.find(options, current) || "—"
        contentItem: Text {
            text: sel.text; color: sel.hovered ? root.darkInk : root.ink
            font.family: "Segoe UI"; font.pixelSize: 12; font.weight: Font.DemiBold
            elide: Text.ElideRight; verticalAlignment: Text.AlignVCenter; rightPadding: 14
            Text { text: "▾"; color: parent.color; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; font.pixelSize: 12 }
        }
        onClicked: list.visible ? list.close() : list.open()
        Popup {
            id: list
            y: sel.height + 4; width: Math.max(sel.width, 220); padding: 4
            height: Math.min(contentItem.implicitHeight + 8, 260)
            background: Rectangle { property bool videoCover: true; property real coverRadius: 11; radius: 11; color: "#101014"; border.width: 1; border.color: "#2a2a30" }
            contentItem: ListView {
                clip: true; implicitHeight: contentHeight; model: sel.options
                delegate: Rectangle {
                    required property var modelData
                    width: ListView.view.width; height: 30; radius: 8
                    opacity: modelData.disabled ? 0.4 : 1
                    color: rowHover.hovered ? root.accent : "transparent"
                    Text {
                        anchors.fill: parent; anchors.margins: 8; text: modelData.label; elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter; font.family: "Segoe UI"; font.pixelSize: 12
                        color: rowHover.hovered ? root.darkInk : root.ink
                    }
                    HoverHandler { id: rowHover }
                    TapHandler { enabled: !modelData.disabled; onTapped: { list.close(); sel.picked(modelData.id) } }
                }
            }
        }
        readonly property bool listOpen: list.visible
    }
    component PeekSlider: Slider {
        id: sl
        Layout.fillWidth: true; implicitHeight: 16; focusPolicy: Qt.NoFocus
        background: Rectangle { y: sl.height / 2 - 2; width: sl.width; height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.12) }
        handle: Rectangle { x: sl.visualPosition * (sl.width - width); y: sl.height / 2 - 7; width: 14; height: 14; radius: 7; color: root.accent }
    }
    component ColorRow: ColumnLayout {
        id: cr
        property string name
        property string key
        property real amount: 0
        property real range: 100
        Layout.fillWidth: true; spacing: 3
        RowLayout {
            Label12 { text: cr.name }
            Text { text: Math.round(cr.amount / cr.range * 100); color: "#8b8e98"; font.family: "Segoe UI"; font.pixelSize: 11 }
        }
        PeekSlider {
            objectName: "peek-" + cr.key
            from: -cr.range; to: cr.range; value: cr.amount
            // Snaps to zero near the middle, so "off" is easy to find again.
            onMoved: root.setColor(cr.key, Math.abs(value) < cr.range * 0.04 ? 0 : value)
        }
    }
    component Glass: Rectangle {
        property bool videoCover: true
        property real coverRadius: 16
        radius: 16; color: "#101014"; border.width: 1; border.color: "#232328"
        TapHandler { }   // clicks on a panel never reach the full screen double-click
    }

    readonly property bool panelsHeld: (!live || !graceOver) && !panelsOff
    readonly property bool listUp: cams.listOpen || sizes.listOpen || rates.listOpen || mics.listOpen || outs.listOpen || fit.listOpen

    Glass {
        id: side
        objectName: "peek-side"
        x: 12; y: 12; width: 240; height: root.height - 24
        visible: root.panelsHeld || root.listUp || root.nearLeft
        ColumnLayout {
            anchors.fill: parent; anchors.margins: 10; spacing: root.height < 700 ? 3 : 5
            Text { text: "Peek"; color: root.accent; font.family: "Segoe UI"; font.pixelSize: 28; font.weight: Font.Black }
            RowLayout {
                spacing: 6
                Rectangle {
                    width: 7; height: 7; radius: 4
                    color: root.recording ? "#ff5265" : root.live ? root.accent : "#5a5d66"
                }
                Label12 {
                    color: root.live ? root.accent : "#8b8e98"
                    text: (root.recording ? "REC " + root.recTime + "  ·  " : "") + (root.live ? Math.round(veyra.captureFps) + (root.boostOn && veyra.submitFpsKnown ? " → " + Math.round(veyra.submitFps) : "") + " fps" + (root.dlssOn ? "  ·  DLSS" : "") : "Not running")
                }
            }
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 29; radius: 10; color: Qt.rgba(1, 1, 1, 0.05)
                Row {
                    anchors.fill: parent; anchors.margins: 2
                    Repeater {
                        model: ["Setup", "Extras"]
                        Rectangle {
                            required property int index
                            required property string modelData
                            objectName: "peek-tab" + index
                            width: parent.width / 2; height: parent.height; radius: 8
                            color: root.tab === index ? Qt.rgba(1, 1, 1, 0.12) : "transparent"
                            Text {
                                anchors.centerIn: parent; text: modelData; font.family: "Segoe UI"; font.pixelSize: 12; font.weight: Font.DemiBold
                                color: root.tab === index ? root.ink : "#8b8e98"
                            }
                            TapHandler { onTapped: root.tab = index }
                        }
                    }
                }
            }
            ColumnLayout {
            visible: root.tab === 0
            Layout.fillWidth: true; spacing: parent.spacing
            Label12 { text: "Video" }
            PeekSelect { id: cams; objectName: "peek-video"; options: veyra.captureDevices; current: veyra.captureDeviceId; onPicked: id => { veyra.captureDeviceId = id; root.restart() } }
            Label12 { text: "Resolution and FPS" }
            RowLayout {
                Layout.fillWidth: true; spacing: 6
                PeekSelect { id: sizes; Layout.preferredWidth: 124; options: veyra.captureResolutionOptions; current: veyra.captureResolutionId; onPicked: id => { veyra.captureResolutionId = id; root.restart() } }
                PeekSelect { id: rates; Layout.preferredWidth: 90; options: veyra.captureFrameRateOptions; current: veyra.captureFrameRateId; onPicked: id => { veyra.captureFrameRateId = id; root.restart() } }
            }
            Label12 { text: "Audio input" }
            PeekSelect { id: mics; options: veyra.captureAudioInputs; current: String(veyra.captureAudioChoice); onPicked: id => { veyra.captureAudioChoice = id; root.restart() } }
            Label12 { text: "Speakers" }
            PeekSelect { id: outs; options: veyra.audioDevices; current: veyra.preferences.audioDevice || ""; onPicked: id => veyra.setPreference("audioDevice", id) }
            Label12 { text: "Picture" }
            PeekSelect {
                id: fit
                options: [{ id: "0", label: "Fit" }, { id: "2", label: "Fill" }, { id: "3", label: "Stretch" }]
                current: String(veyra.aspectMode); onPicked: id => veyra.aspectMode = Number(id)
            }
            Label12 { text: "Volume" }
            PeekSlider { objectName: "peek-volume"; from: 0; to: 1; value: Math.min(1, veyra.volume); onMoved: veyra.volume = value }
            Label12 { text: "Screenshots save to" }
            Label12 { text: veyra.screenshotDirectory; color: "#8ecbff"; font.pixelSize: 11; elide: Text.ElideMiddle }
            RowLayout {
                Layout.fillWidth: true; spacing: 6
                PeekButton { Layout.fillWidth: true; text: "Change…"; onClicked: veyra.chooseScreenshotDirectory() }
                PeekButton { Layout.fillWidth: true; text: "Open"; onClicked: veyra.openScreenshotDirectory() }
            }
            RowLayout {
                visible: root.height >= 600
                Layout.fillWidth: true; spacing: 6; uniformCellSizes: true
                PeekButton {
                    objectName: "peek-dlss"
                    Layout.fillWidth: true; leftPadding: 4; rightPadding: 4; go: root.dlssOn
                    text: root.dlssOn ? "DLSS: On" : "DLSS: Off"
                    onClicked: root.toggleDlss()
                }
                PeekButton {
                    objectName: "peek-boost"
                    Layout.fillWidth: true; leftPadding: 4; rightPadding: 4; go: root.boostOn
                    text: root.boostName + (root.boostOn ? ": On" : ": Off")
                    onClicked: root.toggleBoost()
                }
            }
            }
            ColumnLayout {
                visible: root.tab === 1
                Layout.fillWidth: true; spacing: parent.spacing + 1
                Label12 { text: "Look" }
                RowLayout {
                    Layout.fillWidth: true; spacing: 5
                    PeekButton { objectName: "peek-look-off"; Layout.fillWidth: true; leftPadding: 4; rightPadding: 4; text: "Original"; go: !veyra.colorEnabled; onClicked: root.setLook(0, 0, 0) }
                    PeekButton { objectName: "peek-look-vivid"; Layout.fillWidth: true; leftPadding: 4; rightPadding: 4; text: "Vivid"; onClicked: root.setLook(0, 14, 24) }
                    PeekButton { Layout.fillWidth: true; leftPadding: 4; rightPadding: 4; text: "Brighter"; onClicked: root.setLook(0.5, 0, 6) }
                }
                ColorRow { name: "Brightness"; key: "exposure"; range: 2; amount: veyra.colorExposure }
                ColorRow { name: "Contrast"; key: "contrast"; amount: veyra.colorContrast }
                ColorRow { name: "Color"; key: "saturation"; amount: veyra.colorSaturation }
                Item { implicitHeight: 2 }
                PeekButton { objectName: "peek-stats-button"; Layout.fillWidth: true; go: root.stats; text: root.stats ? "Live stats: On" : "Live stats: Off"; onClicked: root.stats = !root.stats }
                Item { implicitHeight: 2 }
                Label12 { text: "Recordings save to" }
                Label12 { text: veyra.recordingDirectory; color: "#8ecbff"; font.pixelSize: 11; elide: Text.ElideMiddle }
                RowLayout {
                    Layout.fillWidth: true; spacing: 6
                    PeekButton { Layout.fillWidth: true; text: "Change…"; onClicked: veyra.chooseRecordingDirectory() }
                    PeekButton { Layout.fillWidth: true; text: "Open"; onClicked: veyra.openRecordingDirectory() }
                }
            }
            Item { Layout.fillHeight: true }
            Label12 {
                visible: root.height >= 600
                text: "Based on Veyra · GPL-3.0 · DLSS by NVIDIA"; font.pixelSize: 10; color: "#8b8e98"
            }
        }
    }

    Glass {
        id: bar
        objectName: "peek-bar"
        width: buttons.implicitWidth + 20; height: 51
        visible: root.panelsHeld || root.nearBottom
        x: Math.max(0, Math.min(side.visible ? Math.max(264, (root.width + 252 - width) / 2) : (root.width - width) / 2, root.width - width))
        y: root.height - height - 12
        Row {
            id: buttons
            anchors.centerIn: parent; spacing: 6
            PeekButton { objectName: "peek-start"; text: "Start"; go: true; onClicked: root.start() }
            PeekButton { objectName: "peek-stop"; text: "Stop"; onClicked: root.stop() }
            PeekButton { objectName: "peek-mute"; text: veyra.muted ? "Unmute" : "Mute"; onClicked: veyra.muted = !veyra.muted }
            PeekButton { text: "Screenshot"; onClicked: if (root.live) veyra.takeScreenshot() }
            PeekButton {
                id: rec
                objectName: "peek-record"
                text: root.recording ? "■ " + root.recTime : "Record"; onClicked: root.toggleRecord()
                background: Rectangle {
                    radius: 11; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.08)
                    color: root.recording ? "#ff5265" : rec.hovered ? root.accent : Qt.rgba(1, 1, 1, 0.063)
                }
            }
            PeekButton { text: "Float"; onClicked: root.toggleFloat() }
            PeekButton { text: "Full screen"; onClicked: root.full() }
            PeekButton { objectName: "peek-hide"; text: "Hide"; onClicked: root.hidePanels() }
        }
    }

    // Live stats, top right, so they stay clear of the panel. Never part of a recording.
    Glass {
        objectName: "peek-stats"
        visible: root.stats && root.live
        coverRadius: 12; radius: 12
        width: statRow.implicitWidth + 28; height: 46
        x: root.width - width - 12; y: 12
        component Stat: Column {
            property string name
            property string value
            Text { text: parent.value; color: root.accent; font.family: "Segoe UI"; font.pixelSize: 14; font.weight: Font.Bold }
            Text { text: parent.name; color: "#8b8e98"; font.family: "Segoe UI"; font.pixelSize: 10 }
        }
        Row {
            id: statRow
            anchors.centerIn: parent; spacing: 18
            Stat { name: "Card FPS"; value: Math.round(veyra.captureFps) }
            Stat { name: "Screen FPS"; value: veyra.submitFpsKnown ? Math.round(veyra.submitFps) : "—" }
            Stat { name: "Picture"; value: veyra.sourceWidth + "×" + veyra.sourceHeight }
            Stat { visible: veyra.chainTotalMsKnown; name: "Effects"; value: veyra.chainTotalMs.toFixed(1) + " ms" }
            Stat { visible: veyra.gpuUtilizationKnown; name: "GPU"; value: Math.round(veyra.gpuUtilization) + "%" }
            Stat { name: "Dropped"; value: Math.round(veyra.captureDropped) }
        }
    }

    Glass {
        id: note
        function show(t) { noteText.text = t; visible = true; noteOff.restart() }
        visible: false; coverRadius: 11; radius: 11
        width: Math.min(noteText.implicitWidth + 28, root.width - 40); height: noteText.height + 18
        x: (root.width - width) / 2; y: root.stats && root.live ? 68 : 16
        Text { id: noteText; anchors.centerIn: parent; width: Math.min(implicitWidth, root.width - 68); wrapMode: Text.WordWrap; color: root.ink; font.family: "Segoe UI"; font.pixelSize: 13 }
        Timer { id: noteOff; interval: 3500; onTriggered: note.visible = false }
    }

    Shortcut { sequence: "F"; onActivated: root.full() }
    Shortcut { sequence: "H"; onActivated: root.hidePanels() }
    Shortcut { sequence: "R"; onActivated: root.toggleRecord() }
    Shortcut { sequence: "S"; onActivated: root.stats = !root.stats }
    Shortcut { sequence: "M"; onActivated: veyra.muted = !veyra.muted }
    Shortcut { sequence: "Esc"; onActivated: if (root.screenSized) root.visibility = Window.Windowed }

    // The Shenaniganz boot splash, the same one every app in the family has. A click skips it.
    Rectangle {
        id: splash
        objectName: "peek-splash"
        property bool videoCover: true
        property real coverRadius: 0
        property int shown: 0
        readonly property var lines: ["SHENANIGANZ runtime · booting peek.core", "mounting peek://kernel  [ok]", "decrypting assets ███████ 100%", "loading tiles · Peek ui layer", "linking shenaiganz.com · brand manifest", "spawning render surface  [ok]", "build by Tone · Shenaniganz", "Peek ready."]
        anchors.fill: parent; z: 1000; color: "#040605"
        MouseArea { anchors.fill: parent; hoverEnabled: true; onClicked: splash.visible = false }
        Timer { interval: 2400; running: splash.visible; onTriggered: splash.visible = false }
        Timer { interval: 300; repeat: true; running: splash.visible; onTriggered: splash.shown = Math.min(splash.lines.length, splash.shown + 1) }
        Canvas {
            id: rain
            readonly property string glyphs: "アイウエオカキクケコサシスセソ0123456789ABCDEFGHJKLMNPQRSTUVWXYZ<>/=+*#"
            property var drops: []
            anchors.fill: parent
            Timer { interval: 40; repeat: true; running: splash.visible; onTriggered: rain.requestPaint() }
            onPaint: {
                const c = getContext("2d"), n = Math.ceil(width / 16)
                const pick = () => glyphs[Math.floor(Math.random() * glyphs.length)]
                while (drops.length < n) drops.push(-Math.random() * 40)
                c.fillStyle = "rgba(4,6,5,0.14)"; c.fillRect(0, 0, width, height)
                c.font = "16px Consolas"
                for (let i = 0; i < n; i++) {
                    const y = drops[i] * 16
                    c.fillStyle = "rgba(255,255,255,0.8)"; c.fillText(pick(), i * 16, y)
                    c.fillStyle = "rgba(57,211,83,0.7)"; c.fillText(pick(), i * 16, y - 16)
                    drops[i] = y > height && Math.random() > 0.97 ? -Math.random() * 20 : drops[i] + 0.9
                }
            }
        }
        Rectangle { anchors.centerIn: parent; width: 520; height: 360; radius: 60; color: "#040605"; opacity: 0.72 }
        Column {
            anchors.centerIn: parent; spacing: 8
            Image { anchors.horizontalCenter: parent.horizontalCenter; width: 104; height: 104; source: "data:image/png;base64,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" }
            Item { width: 1; height: 6 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "S H E N A N I G A N Z"; color: root.accent; font.family: "Consolas"; font.pixelSize: 12; font.letterSpacing: 6 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Peek"; color: "white"; font.family: "Arial Black"; font.weight: Font.Black; font.pixelSize: 62 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "capture card, no lag"; color: root.accent; font.family: "Consolas"; font.pixelSize: 13 }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter; width: 340; height: 4; color: "#1effffff"
                Rectangle { height: 4; color: root.accent; NumberAnimation on width { from: 0; to: 340; duration: 2300 } }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "made by Tone · shenaiganz.com"; color: "#73ffffff"; font.family: "Consolas"; font.pixelSize: 11 }
        }
        Text {
            anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 18
            color: root.accent; font.family: "Consolas"; font.pixelSize: 12; lineHeight: 1.4
            text: splash.lines.slice(0, splash.shown).slice(-5).map(l => "> " + l).join("\n")
        }
    }
}
