import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: osd

    // When true (e.g. Control Center is open), level changes update tracked state
    // without popping up a redundant OSD.
    property bool suppress: false

    // Volume feedback chime (plays when no media is playing)
    property bool volumeFeedbackEnabled: true
    property string volumeFeedbackSound: "/usr/share/sounds/ocean/stereo/audio-volume-change.oga"
    property double lastVolSoundMs: 0

    // Active OSD state
    // mode: "volume" | "mic" | "brightness" | "media"
    property string mode: "volume"
    property bool showing: false
    property real value: 0        // 0..1+ for volume/mic/brightness percentage
    property bool muted: false
    property string title: ""
    property string subtitle: ""
    property string iconText: ""
    property color accentColor: "#89b4fa"
    property bool mediaPlaying: false
    property string mediaArtUrl: ""

    // Startup guard so initial bindings do not flash the OSD on reload
    property bool ready: false
    Timer {
        id: readyTimer
        interval: 900
        running: true
        repeat: false
        onTriggered: {
            osd.syncSinkState(false)
            osd.syncSourceState(false)
            osd.ready = true
        }
    }

    Timer {
        id: hideTimer
        interval: 1800
        repeat: false
        onTriggered: osd.showing = false
    }

    // Track last known states to deduplicate noisy signals
    property var sink: Pipewire.defaultAudioSink
    property var source: Pipewire.defaultAudioSource
    property var lastSinkRef: null
    property int lastSinkVol: -1
    property bool lastSinkMuted: false

    property var lastSourceRef: null
    property int lastSourceVol: -1
    property bool lastSourceMuted: false

    property string backlightPath: ""
    property int maxBrightness: 100
    property int lastBrightnessPct: -1
    property bool brightnessInitialized: false

    PwObjectTracker {
        objects: [osd.sink, osd.source]
    }

    // --- Icon helpers (matching shell.qml & ControlCenter.qml) ---
    function volumeIcon(pct, isMuted) {
        if (isMuted || pct <= 0) return "󰝟"
        if (pct < 35) return "󰕿"
        if (pct < 70) return "󰖀"
        return "󰕾"
    }

    function micIcon(isMuted) {
        return isMuted ? "󰍭" : "󰍬"
    }

    function brightnessIcon(pct) {
        if (pct < 34) return "󰃞"
        if (pct < 67) return "󰃟"
        return "󰃠"
    }

    function showLevel(kind, pct, isMuted, label) {
        if (!osd.ready || osd.suppress) return
        osd.mode = kind
        osd.value = Math.max(0, pct)
        osd.muted = Boolean(isMuted)
        osd.title = label
        osd.subtitle = ""
        osd.mediaArtUrl = ""

        if (kind === "volume") {
            osd.iconText = osd.volumeIcon(pct, isMuted)
            osd.accentColor = isMuted ? "#f38ba8" : "#89b4fa"
        } else if (kind === "mic") {
            osd.iconText = osd.micIcon(isMuted)
            osd.accentColor = isMuted ? "#f38ba8" : "#94e2d5"
        } else if (kind === "brightness") {
            osd.iconText = osd.brightnessIcon(pct)
            osd.accentColor = "#f9e2af"
        }

        osd.showing = true
        hideTimer.restart()
    }

    function showMedia(player, playing) {
        if (!osd.ready || !player) return
        osd.mode = "media"
        osd.mediaPlaying = Boolean(playing)
        osd.muted = false
        osd.accentColor = playing ? "#cba6f7" : "#a6adc8"
        osd.iconText = playing ? "󰐊" : "󰏤"

        let t = (player.trackTitle || "").trim()
        let a = (player.trackArtist || "").trim()
        let album = (player.trackAlbum || "").trim()
        let id = (player.identity || "Media").trim()

        osd.title = t.length > 0 ? t : (playing ? "Playing" : "Paused")
        if (a.length > 0) osd.subtitle = a
        else if (album.length > 0) osd.subtitle = album
        else osd.subtitle = id

        osd.mediaArtUrl = player.trackArtUrl ? String(player.trackArtUrl) : ""

        osd.showing = true
        hideTimer.restart()
    }

    function isAnyMediaPlaying() {
        let list = Mpris.players.values
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].isPlaying) return true
        }
        return false
    }

    function playVolumeFeedback() {
        if (!osd.ready || !osd.volumeFeedbackEnabled || !osd.volumeFeedbackSound) return
        if (osd.isAnyMediaPlaying()) return
        let now = Date.now()
        if (now - osd.lastVolSoundMs < 120) return
        osd.lastVolSoundMs = now
        Quickshell.execDetached(["pw-play", osd.volumeFeedbackSound])
    }

    // --- Volume monitoring (Pipewire default sink) ---
    function syncSinkState(notify) {
        let s = osd.sink
        if (!s || !s.audio) {
            osd.lastSinkRef = s
            osd.lastSinkVol = -1
            osd.lastSinkMuted = false
            return
        }
        let pct = Math.round(Math.max(0, s.audio.volume) * 100)
        let isMuted = Boolean(s.audio.muted)

        // When switching default sink (e.g. speakers <-> headphones), sync without flashing OSD
        if (osd.lastSinkRef !== s) {
            let switchedFromReal = osd.lastSinkRef !== null
            osd.lastSinkRef = s
            osd.lastSinkVol = pct
            osd.lastSinkMuted = isMuted
            if (switchedFromReal && !isMuted && pct > 0) {
                osd.playVolumeFeedback()
            }
            return
        }

        if (pct !== osd.lastSinkVol || isMuted !== osd.lastSinkMuted) {
            let volChanged = pct !== osd.lastSinkVol
            let unmuted = osd.lastSinkMuted && !isMuted
            osd.lastSinkVol = pct
            osd.lastSinkMuted = isMuted
            if (notify) {
                if (!isMuted && pct > 0 && (volChanged || unmuted)) {
                    osd.playVolumeFeedback()
                }
                osd.showLevel("volume", pct, isMuted, isMuted ? "Muted" : "Volume")
            }
        }
    }

    onSinkChanged: osd.syncSinkState(false)

    Connections {
        target: (osd.sink && osd.sink.audio) ? osd.sink.audio : null
        function onVolumeChanged() { osd.syncSinkState(true) }
        function onMutedChanged() { osd.syncSinkState(true) }
    }

    // --- Mic monitoring (Pipewire default source) ---
    function syncSourceState(notify) {
        let s = osd.source
        if (!s || !s.audio) {
            osd.lastSourceRef = s
            osd.lastSourceVol = -1
            osd.lastSourceMuted = false
            return
        }
        let pct = Math.round(Math.max(0, s.audio.volume) * 100)
        let isMuted = Boolean(s.audio.muted)

        if (osd.lastSourceRef !== s) {
            osd.lastSourceRef = s
            osd.lastSourceVol = pct
            osd.lastSourceMuted = isMuted
            return
        }

        if (pct !== osd.lastSourceVol || isMuted !== osd.lastSourceMuted) {
            osd.lastSourceVol = pct
            osd.lastSourceMuted = isMuted
            if (notify) {
                osd.showLevel("mic", pct, isMuted, isMuted ? "Mic Muted" : "Microphone")
            }
        }
    }

    onSourceChanged: osd.syncSourceState(false)

    Connections {
        target: (osd.source && osd.source.audio) ? osd.source.audio : null
        function onVolumeChanged() { osd.syncSourceState(true) }
        function onMutedChanged() { osd.syncSourceState(true) }
    }

    // --- Brightness monitoring (sysfs FileView polling, zero subprocess forks) ---
    Process {
        id: findBacklightProc
        command: ["sh", "-c", "for d in /sys/class/backlight/*; do [ -f \"$d/brightness\" ] && [ -f \"$d/max_brightness\" ] && echo \"$d\" && break; done"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                let p = this.text.trim()
                if (p.length > 0) {
                    osd.backlightPath = p
                }
            }
        }
    }

    FileView {
        id: maxBrightFile
        path: osd.backlightPath.length > 0 ? (osd.backlightPath + "/max_brightness") : ""
        onLoaded: {
            let maxVal = parseInt(this.text().trim())
            if (!isNaN(maxVal) && maxVal > 0) {
                osd.maxBrightness = maxVal
                curBrightFile.reload()
            }
        }
    }

    FileView {
        id: curBrightFile
        path: osd.backlightPath.length > 0 ? (osd.backlightPath + "/brightness") : ""
        onLoaded: {
            let curVal = parseInt(this.text().trim())
            if (isNaN(curVal) || osd.maxBrightness <= 0) return
            let pct = Math.max(0, Math.min(100, Math.round((curVal / osd.maxBrightness) * 100)))
            if (!osd.brightnessInitialized) {
                osd.lastBrightnessPct = pct
                osd.brightnessInitialized = true
                return
            }
            if (pct !== osd.lastBrightnessPct) {
                osd.lastBrightnessPct = pct
                osd.showLevel("brightness", pct, false, "Brightness")
            }
        }
    }

    Timer {
        interval: 120
        running: osd.backlightPath.length > 0
        repeat: true
        onTriggered: curBrightFile.reload()
    }

    // --- Media monitoring (MPRIS players) ---
    Instantiator {
        model: Mpris.players
        delegate: QtObject {
            id: playerTracker
            required property var modelData
            property bool initialized: false
            property bool lastPlaying: false
            property string lastTitle: ""

            Component.onCompleted: {
                if (modelData) {
                    lastPlaying = Boolean(modelData.isPlaying)
                    lastTitle = String(modelData.trackTitle || "")
                }
                initialized = true
            }

            property Connections conn: Connections {
                target: playerTracker.modelData
                function onIsPlayingChanged() {
                    let p = playerTracker.modelData
                    if (!p || !playerTracker.initialized) return
                    let nowPlaying = Boolean(p.isPlaying)
                    if (nowPlaying !== playerTracker.lastPlaying) {
                        playerTracker.lastPlaying = nowPlaying
                        playerTracker.lastTitle = String(p.trackTitle || "")
                        osd.showMedia(p, nowPlaying)
                    }
                }
                function onTrackTitleChanged() {
                    let p = playerTracker.modelData
                    if (!p || !playerTracker.initialized) return
                    let nextTitle = String(p.trackTitle || "")
                    if (nextTitle.length > 0 && nextTitle !== playerTracker.lastTitle) {
                        playerTracker.lastTitle = nextTitle
                        playerTracker.lastPlaying = Boolean(p.isPlaying)
                        if (p.isPlaying) {
                            osd.showMedia(p, true)
                        }
                    }
                }
            }
        }
    }

    // --- Overlay window geometry & click-through ---
    visible: osd.showing || card.opacity > 0.01
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    anchors {
        right: true
    }
    margins {
        right: 10
    }

    implicitWidth: 100
    implicitHeight: 220
    color: "transparent"

    Rectangle {
        id: card
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter

        width: osd.mode === "media" ? 84 : 52
        implicitHeight: osd.mode === "media" ? (mediaCol.implicitHeight + 22) : 196
        height: implicitHeight
        radius: 14
        color: "#f0181825"
        border.width: 1
        border.color: Qt.rgba(osd.accentColor.r, osd.accentColor.g, osd.accentColor.b, 0.35)

        opacity: osd.showing ? 1.0 : 0.0
        Behavior on opacity {
            NumberAnimation {
                duration: osd.showing ? 120 : 180
                easing.type: Easing.OutCubic
            }
        }

        transform: Translate {
            x: osd.showing ? 0 : 14
            Behavior on x {
                NumberAnimation {
                    duration: osd.showing ? 150 : 180
                    easing.type: Easing.OutCubic
                }
            }
        }

        Behavior on width {
            NumberAnimation {
                duration: 140
                easing.type: Easing.OutCubic
            }
        }

        Behavior on height {
            NumberAnimation {
                duration: 140
                easing.type: Easing.OutCubic
            }
        }

        // --- Volume / Mic / Brightness vertical column layout ---
        ColumnLayout {
            id: levelCol
            visible: osd.mode !== "media"
            anchors.fill: parent
            anchors.topMargin: 14
            anchors.bottomMargin: 14
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            spacing: 10

            Text {
                text: osd.iconText
                color: osd.accentColor
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeIcon + 2
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
            }

            Rectangle {
                id: progressTrack
                Layout.alignment: Qt.AlignHCenter
                Layout.fillHeight: true
                implicitWidth: 7
                width: 7
                radius: 4
                color: "#313244"

                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: Math.max(0, Math.min(1, osd.value / 100)) * parent.height
                    radius: 4
                    color: osd.muted ? "#6c7086" : osd.accentColor

                    Behavior on height {
                        NumberAnimation {
                            duration: 75
                            easing.type: Easing.OutCubic
                        }
                    }
                }
            }

            Text {
                text: Math.round(osd.value) + "%"
                color: osd.muted ? "#6c7086" : "#cdd6f4"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSecondary
                font.bold: true
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
            }
        }

        // --- Media vertical column layout ---
        ColumnLayout {
            id: mediaCol
            visible: osd.mode === "media"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 52
                Layout.preferredHeight: 52
                radius: 10
                color: "#252536"
                clip: true

                Image {
                    id: artImage
                    anchors.fill: parent
                    source: osd.mediaArtUrl
                    fillMode: Image.PreserveAspectCrop
                    visible: status === Image.Ready
                }

                Text {
                    anchors.centerIn: parent
                    visible: artImage.status !== Image.Ready
                    text: osd.iconText
                    color: osd.accentColor
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeIcon + 4
                }
            }

            Text {
                text: osd.mediaPlaying ? "󰐊" : "󰏤"
                color: osd.accentColor
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeIcon
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
            }

            Text {
                text: osd.title
                color: "#cdd6f4"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSecondary
                font.bold: true
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
            }

            Text {
                text: osd.subtitle
                color: "#a6adc8"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSmall
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                Layout.fillWidth: true
                visible: osd.subtitle.length > 0
            }
        }
    }
}
