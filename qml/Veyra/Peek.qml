// Peek: the Shenaniganz capture card viewer, on the Veyra engine.
// Copyright (c) 2026 Tony Love Curd (Shenaniganz). GPL-3.0-only, see LICENSE.
// Based on Veyra (c) 2026 Likely7 and Veyra contributors: https://github.com/Likely7/Veyra-NRVideo
//
// Same layout as the original Peek: settings on the left, buttons along the bottom,
// both hiding while you play. DLSS starts off, so the picture is plain passthrough.
// Panels carry videoCover so main.cpp cuts them out of the native video window.
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Window {
    id: root
    width: 1280; height: 720
    minimumWidth: 640; minimumHeight: 520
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
        if (veyra.captureQueryBusy || veyra.captureResolutionId) return
        let best = null, bestArea = 0
        for (const o of veyra.captureResolutionOptions) {
            const m = /^(\d+)x(\d+)$/.exec(String(o.id))
            if (!m || Number(m[2]) > 1080) continue
            const area = Number(m[1]) * Number(m[2])
            if (area > bestArea) { bestArea = area; best = o.id }
        }
        if (best) veyra.captureResolutionId = best
    }
    function start() {
        panelsOff = false; message = ""
        if (veyra.captureQueryBusy) { message = "Still reading your capture card. Try again in a second."; return }
        if (!veyra.captureDevices.length) { message = "No capture card found. Plug it in, then press Start."; veyra.refreshCaptureDevices(); return }
        if (live) veyra.stopPlayback()
        if (veyra.startCaptureSession()) { graceOver = false; grace.restart() }
    }
    function stop() { veyra.stopPlayback(); message = "Press Start to begin." }
    function restart() { if (live) start() }
    // Off means every effect is off, so the card's own picture reaches the screen.
    function plainPicture() {
        if (veyra.srEnabled) veyra.srEnabled = false
        if (veyra.nrEnabled) veyra.nrEnabled = false
        if (veyra.fgEnabled) veyra.fgEnabled = false
    }
    function toggleDlss() {
        if (dlssOn) { plainPicture(); note.show("DLSS off"); return }
        if (dlssInfo.available !== true) { note.show("DLSS needs an NVIDIA RTX card and its DLSS file."); return }
        veyra.videoSrQuality = 0            // 0 = DLSS
        veyra.srTargetFollowDisplay = true  // upscale to the screen Peek is on
        veyra.srEnabled = true
        note.show(veyra.srEnabled ? "DLSS on" : "DLSS could not start")
    }
    function full() { visibility = screenSized ? Window.Windowed : Window.FullScreen }
    function toggleFloat() {
        if (screenSized) visibility = Window.Windowed
        floating = !floating
        if (floating) { width = 640; height = 520 }
    }
    function hidePanels() { panelsOff = true; graceOver = true }

    onVisibilityChanged: () => veyra.setPresentationFullscreen(root.visibility === Window.FullScreen)
    Component.onCompleted: {
        plainPicture()
        veyra.refreshCaptureDevices(); veyra.refreshAudioDevices()
    }
    Timer { id: grace; interval: 2500; onTriggered: root.graceOver = true }
    Connections {
        target: veyra
        function onCaptureChanged() { root.pickDefaults() }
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
                    Rectangle {   // a circle stretched into an oval
                        anchors.centerIn: parent; width: 116; height: 116; radius: 58; color: "white"; antialiasing: true
                        transform: Scale { origin.x: 58; origin.y: 58; yScale: 136 / 116 * eyes.squash }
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
            Label12 {
                color: root.accent
                text: root.live ? Math.round(veyra.captureFps) + " fps" + (root.dlssOn ? "  ·  DLSS" : "") : "Not running"
            }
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
            Slider {
                id: vol
                objectName: "peek-volume"
                Layout.fillWidth: true; implicitHeight: 16; from: 0; to: 1; focusPolicy: Qt.NoFocus
                value: Math.min(1, veyra.volume); onMoved: veyra.volume = value
                background: Rectangle {
                    y: vol.height / 2 - 2; width: vol.width; height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.12)
                }
                handle: Rectangle { x: vol.visualPosition * (vol.width - width); y: vol.height / 2 - 7; width: 14; height: 14; radius: 7; color: root.accent }
            }
            Label12 { text: "Screenshots save to" }
            Label12 { text: veyra.screenshotDirectory; color: "#8ecbff"; font.pixelSize: 11; elide: Text.ElideMiddle }
            RowLayout {
                Layout.fillWidth: true; spacing: 6
                PeekButton { Layout.fillWidth: true; text: "Change…"; onClicked: veyra.chooseScreenshotDirectory() }
                PeekButton { Layout.fillWidth: true; text: "Open"; onClicked: veyra.openScreenshotDirectory() }
            }
            PeekButton {
                objectName: "peek-dlss"
                visible: root.height >= 600
                Layout.fillWidth: true; go: root.dlssOn
                text: root.dlssOn ? "DLSS: On" : "DLSS: Off"
                onClicked: root.toggleDlss()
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
            PeekButton { text: "Float"; onClicked: root.toggleFloat() }
            PeekButton { text: "Full screen"; onClicked: root.full() }
            PeekButton { objectName: "peek-hide"; text: "Hide"; onClicked: root.hidePanels() }
        }
    }

    Glass {
        id: note
        function show(t) { noteText.text = t; visible = true; noteOff.restart() }
        visible: false; coverRadius: 11; radius: 11
        width: Math.min(noteText.implicitWidth + 28, root.width - 40); height: noteText.height + 18
        x: (root.width - width) / 2; y: 16
        Text { id: noteText; anchors.centerIn: parent; width: Math.min(implicitWidth, root.width - 68); wrapMode: Text.WordWrap; color: root.ink; font.family: "Segoe UI"; font.pixelSize: 13 }
        Timer { id: noteOff; interval: 3500; onTriggered: note.visible = false }
    }

    Shortcut { sequence: "F"; onActivated: root.full() }
    Shortcut { sequence: "H"; onActivated: root.hidePanels() }
    Shortcut { sequence: "M"; onActivated: veyra.muted = !veyra.muted }
    Shortcut { sequence: "Esc"; onActivated: if (root.screenSized) root.visibility = Window.Windowed }
}
