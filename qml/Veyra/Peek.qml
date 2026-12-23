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
    visible: true
    color: "black"
    title: "Peek"
    flags: Qt.Window | (floating ? Qt.WindowStaysOnTopHint : 0)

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
            const words = ["capture", "hdmi", "usb video", "cam link", "elgato", "avermedia", "acer"]
            const hit = real.find(d => words.some(w => d.label.toLowerCase().includes(w)))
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
        if (dlssTried || !saved.dlss || dlssInfo.available !== true) return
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
        if (boostTried || !saved.boost || boostInfo.available !== true) return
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
}
