import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: cc

    property bool open: false
    property var wifiDevice: null
    property var clipboardHistory: []
    property string activeTab: "wifi"
    property var selectedNetwork: null
    property string connectingNetworkName: ""
    property string wifiError: ""
    property bool wifiScanning: false

    property bool airplaneMode: false
    property int btConnectedCount: {
        let count = 0
        if (btAdapter && btAdapter.devices) {
            let vals = btAdapter.devices.values
            for (let i = 0; i < vals.length; i++) {
                if (vals[i] && vals[i].connected) count++
            }
        }
        return count
    }
    property var btDevicesSorted: {
        if (!btAdapter || !btAdapter.devices) return []
        let vals = btAdapter.devices.values.filter(d => d !== null)
        vals.sort((a, b) => {
            if (a.connected !== b.connected) return a.connected ? -1 : 1
            if (a.paired !== b.paired) return a.paired ? -1 : 1
            let na = (a.deviceName || a.name || a.address || "").toLowerCase()
            let nb = (b.deviceName || b.name || b.address || "").toLowerCase()
            return na < nb ? -1 : (na > nb ? 1 : 0)
        })
        return vals
    }

    property int brightness: 50
    property string pendingPower: "" // "", "logout", "suspend", "reboot", "poweroff"

    property int mediaPlayerIndex: 0
    property real mediaPosition: 0

    signal closeRequested()
    signal copyItem(var item)
    signal deleteClipItem(int index)
    signal clearClipboard()

    property var sink: Pipewire.defaultAudioSink
    property var source: Pipewire.defaultAudioSource
    property var sinks: Pipewire.nodes.values.filter(n => n && n.isSink && !n.isStream && n.audio !== null)
    property var sources: Pipewire.nodes.values.filter(n => n && !n.isSink && !n.isStream && n.audio !== null && !(n.name && n.name.endsWith(".monitor")))
    property var bat: UPower.displayDevice
    property var btAdapter: Bluetooth.defaultAdapter

    property var mediaPlayers: Mpris.players.values.filter(p => p !== null)
    property var activePlayer: {
        let list = mediaPlayers
        if (list.length === 0) return null
        if (mediaPlayerIndex >= 0 && mediaPlayerIndex < list.length) {
            let candidate = list[mediaPlayerIndex]
            if (candidate && candidate.isPlaying) return candidate
        }
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].isPlaying) return list[i]
        }
        if (mediaPlayerIndex >= 0 && mediaPlayerIndex < list.length && list[mediaPlayerIndex]) {
            return list[mediaPlayerIndex]
        }
        return list[0]
    }

    PwObjectTracker {
        objects: [cc.sink, cc.source]
    }

    visible: open
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: selectedNetwork !== null ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // Read current screen brightness when panel opens
    Process {
        id: brightProc
        command: ["brightnessctl", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                let parts = this.text.trim().split(",")
                if (parts.length >= 4) {
                    let pct = parseInt(parts[3].replace("%", ""))
                    if (!isNaN(pct)) cc.brightness = pct
                }
            }
        }
    }

    // Read rfkill JSON to reflect real Airplane Mode state
    Process {
        id: rfkillProc
        command: ["rfkill", "-J"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let data = JSON.parse(this.text)
                    let devs = data.rfkilldevices || []
                    if (devs.length === 0) {
                        cc.airplaneMode = false
                        return
                    }
                    let allBlocked = true
                    for (let i = 0; i < devs.length; i++) {
                        let d = devs[i]
                        if (d.soft !== "blocked" && d.hard !== "blocked") {
                            allBlocked = false
                            break
                        }
                    }
                    cc.airplaneMode = allBlocked
                } catch (e) {
                    // Leave previous value unchanged if output is unavailable
                }
            }
        }
    }

    Timer {
        id: rfkillRefreshTimer
        interval: 600
        repeat: false
        onTriggered: rfkillProc.running = true
    }

    // Wi-Fi rescan via nmcli
    Process {
        id: wifiRescanProc
        command: ["nmcli", "device", "wifi", "rescan"]
        onExited: () => {
            wifiScanEndTimer.restart()
        }
    }

    Timer {
        id: wifiScanEndTimer
        interval: 1500
        repeat: false
        onTriggered: cc.wifiScanning = false
    }

    Timer {
        id: btScanStopTimer
        interval: 12000
        repeat: false
        onTriggered: {
            if (cc.btAdapter && cc.btAdapter.discovering) {
                cc.btAdapter.discovering = false
            }
        }
    }

    // Keep media progress updated smoothly while Media tab is visible
    Timer {
        id: mediaPosTimer
        interval: 1000
        repeat: true
        running: cc.open && cc.activeTab === "media" && cc.activePlayer !== null && cc.activePlayer.isPlaying
        onTriggered: {
            if (cc.activePlayer && cc.activePlayer.positionSupported) {
                cc.mediaPosition = cc.activePlayer.position
            }
        }
    }

    onActivePlayerChanged: {
        if (activePlayer && activePlayer.positionSupported) {
            mediaPosition = activePlayer.position
        } else {
            mediaPosition = 0
        }
    }

    function setBrightness(pct) {
        let clamped = Math.max(5, Math.min(100, Math.round(pct)))
        cc.brightness = clamped
        Quickshell.execDetached(["brightnessctl", "set", clamped + "%"])
    }

    function toggleAirplaneMode() {
        let enable = !cc.airplaneMode
        cc.airplaneMode = enable
        if (enable) {
            Quickshell.execDetached(["rfkill", "block", "all"])
        } else {
            Quickshell.execDetached(["rfkill", "unblock", "all"])
        }
        rfkillRefreshTimer.restart()
    }

    function toggleBluetooth() {
        if (!btAdapter) return
        if (btAdapter.state === BluetoothAdapterState.Blocked) {
            Quickshell.execDetached(["rfkill", "unblock", "bluetooth"])
            btAdapter.enabled = true
        } else {
            btAdapter.enabled = !btAdapter.enabled
        }
        rfkillRefreshTimer.restart()
    }

    function triggerWifiRescan() {
        if (cc.wifiScanning) return
        cc.wifiScanning = true
        cc.wifiError = ""
        if (cc.wifiDevice) cc.wifiDevice.scannerEnabled = true
        wifiRescanProc.running = true
    }

    function toggleBtScan() {
        if (!btAdapter || !btAdapter.enabled) return
        if (btAdapter.discovering) {
            btAdapter.discovering = false
            btScanStopTimer.stop()
        } else {
            btAdapter.discovering = true
            btScanStopTimer.restart()
        }
    }

    function runPowerAction(action) {
        cc.pendingPower = ""
        cc.closeRequested()
        if (action === "logout") {
            Quickshell.execDetached(["pkill", "-TERM", "-x", "dwl"])
        } else {
            Quickshell.execDetached(["systemctl", action])
        }
    }

    function startWifiConnect(network, psk) {
        if (!network) return
        cc.connectingNetworkName = network.name
        cc.wifiError = ""
        wifiConnectTimer.restart()
        if (psk !== undefined && psk !== null) {
            network.connectWithPsk(psk)
        } else {
            network.connect()
        }
    }

    function formatTime(secs) {
        if (secs === undefined || secs === null || isNaN(secs) || secs < 0) return "0:00"
        let total = Math.floor(secs)
        let m = Math.floor(total / 60)
        let s = total % 60
        return m + ":" + (s < 10 ? "0" : "") + s
    }

    function isClipImage(item) {
        return typeof item === "object" && item !== null && item.type === "image" && !!item.path
    }

    function clipText(item) {
        if (typeof item === "string") return item
        if (typeof item === "object" && item !== null && typeof item.text === "string") return item.text
        return ""
    }

    function clipImageBadge(item) {
        if (!isClipImage(item)) return ""
        let mime = item.mime || "image/png"
        let parts = mime.split("/")
        return (parts.length > 1 ? parts[1] : mime).toUpperCase()
    }

    function connectedWifiName() {
        if (!Networking.wifiEnabled || !wifiDevice || !wifiDevice.networks) return "Off"
        let vals = wifiDevice.networks.values
        for (let i = 0; i < vals.length; i++) {
            if (vals[i] && vals[i].connected) return vals[i].name
        }
        return "On"
    }

    Timer {
        id: wifiConnectTimer
        interval: 15000
        repeat: false
        onTriggered: {
            if (cc.connectingNetworkName !== "") {
                cc.wifiError = "Connection timed out for " + cc.connectingNetworkName
                cc.connectingNetworkName = ""
            }
        }
    }

    onOpenChanged: {
        if (wifiDevice) wifiDevice.scannerEnabled = open && activeTab === "wifi"
        if (open) {
            brightProc.running = true
            rfkillProc.running = true
            if (activePlayer && activePlayer.positionSupported) {
                mediaPosition = activePlayer.position
            }
        } else {
            selectedNetwork = null
            connectingNetworkName = ""
            wifiError = ""
            wifiConnectTimer.stop()
            wifiScanEndTimer.stop()
            wifiScanning = false
            btScanStopTimer.stop()
            if (btAdapter && btAdapter.discovering) btAdapter.discovering = false
            pendingPower = ""
        }
    }

    onActiveTabChanged: {
        if (wifiDevice) wifiDevice.scannerEnabled = open && activeTab === "wifi"
        if (activeTab !== "bluetooth" && btAdapter && btAdapter.discovering) {
            btAdapter.discovering = false
            btScanStopTimer.stop()
        }
        if (activeTab === "media" && activePlayer && activePlayer.positionSupported) {
            mediaPosition = activePlayer.position
        }
    }

    // Full-screen transparent overlay to catch outside clicks
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    color: "transparent"

    MouseArea {
        anchors.fill: parent
        onClicked: cc.closeRequested()
    }

    // Visible Control Center Card
    Rectangle {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 36
        anchors.rightMargin: 8

        width: 380
        height: mainCol.implicitHeight + 28
        radius: 12
        color: "#f5181825"
        border.color: "#313244"
        border.width: 1

        // Absorb clicks inside the card
        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: mainCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 11

            // --- 2x3 Quick Toggle Tiles ---
            GridLayout {
                Layout.fillWidth: true
                columns: 3
                rowSpacing: 8
                columnSpacing: 8

                // 1. Wi-Fi Tile
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    radius: 10
                    color: Networking.wifiEnabled ? "#89b4fa" : "#252536"

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        anchors.topMargin: 6
                        anchors.bottomMargin: 6
                        spacing: 2
                        Text {
                            text: Networking.wifiEnabled ? "󰤨  Wi-Fi" : "󰤭  Wi-Fi"
                            color: Networking.wifiEnabled ? "#11111b" : "#cdd6f4"
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: cc.connectedWifiName()
                            color: Networking.wifiEnabled ? "#1e1e2e" : "#a6adc8"
                            font.pixelSize: Theme.fontSizeSmall
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            Networking.wifiEnabled = !Networking.wifiEnabled
                            rfkillRefreshTimer.restart()
                        }
                    }
                }

                // 2. Bluetooth Tile
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    radius: 10
                    property bool btOn: cc.btAdapter !== null && cc.btAdapter.enabled
                    color: btOn ? "#cba6f7" : "#252536"

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        anchors.topMargin: 6
                        anchors.bottomMargin: 6
                        spacing: 2
                        Text {
                            text: parent.parent.btOn ? "󰂯  Bluetooth" : "󰂲  Bluetooth"
                            color: parent.parent.btOn ? "#11111b" : "#cdd6f4"
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: {
                                if (!cc.btAdapter) return "N/A"
                                if (cc.btAdapter.state === BluetoothAdapterState.Blocked) return "Blocked"
                                if (!cc.btAdapter.enabled) return "Off"
                                if (cc.btConnectedCount > 0) return cc.btConnectedCount + " connected"
                                return "On"
                            }
                            color: parent.parent.btOn ? "#1e1e2e" : "#a6adc8"
                            font.pixelSize: Theme.fontSizeSmall
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: cc.btAdapter ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: cc.toggleBluetooth()
                    }
                }

                // 3. Airplane Mode Tile
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    radius: 10
                    color: cc.airplaneMode ? "#f9e2af" : "#252536"

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        anchors.topMargin: 6
                        anchors.bottomMargin: 6
                        spacing: 2
                        Text {
                            text: cc.airplaneMode ? "󰀝  Airplane" : "󰀞  Airplane"
                            color: cc.airplaneMode ? "#11111b" : "#cdd6f4"
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: cc.airplaneMode ? "On" : "Off"
                            color: cc.airplaneMode ? "#1e1e2e" : "#a6adc8"
                            font.pixelSize: Theme.fontSizeSmall
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cc.toggleAirplaneMode()
                    }
                }

                // 4. Sound Mute Tile
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    radius: 10
                    property bool muted: sink && sink.audio && sink.audio.muted
                    color: muted ? "#f38ba8" : "#252536"

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        anchors.topMargin: 6
                        anchors.bottomMargin: 6
                        spacing: 2
                        Text {
                            text: parent.parent.muted ? "󰝟  Muted" : "󰕾  Sound"
                            color: parent.parent.muted ? "#11111b" : "#cdd6f4"
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: (sink && sink.audio) ? Math.round(sink.audio.volume * 100) + "%" : "--"
                            color: parent.parent.muted ? "#1e1e2e" : "#a6adc8"
                            font.pixelSize: Theme.fontSizeSmall
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (sink && sink.audio) sink.audio.muted = !sink.audio.muted
                        }
                    }
                }

                // 5. Mic Mute Tile
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    radius: 10
                    property bool muted: source && source.audio && source.audio.muted
                    color: muted ? "#f38ba8" : "#252536"

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        anchors.topMargin: 6
                        anchors.bottomMargin: 6
                        spacing: 2
                        Text {
                            text: parent.parent.muted ? "󰍭  Muted" : "󰍬  Mic"
                            color: parent.parent.muted ? "#11111b" : "#cdd6f4"
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: (source && source.audio) ? Math.round(source.audio.volume * 100) + "%" : "--"
                            color: parent.parent.muted ? "#1e1e2e" : "#a6adc8"
                            font.pixelSize: Theme.fontSizeSmall
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (source && source.audio) source.audio.muted = !source.audio.muted
                        }
                    }
                }

                // 6. Battery Info Tile
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    radius: 10
                    color: "#252536"

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        anchors.topMargin: 6
                        anchors.bottomMargin: 6
                        spacing: 2
                        Text {
                            text: {
                                if (!bat || !bat.ready) return "󰁹  Battery"
                                let icon = bat.state === UPowerDeviceState.Charging ? "󰂄  " : "󰁹  "
                                return icon + Math.round(bat.percentage * 100) + "%"
                            }
                            color: "#a6e3a1"
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: (bat && bat.ready) ? Math.abs(bat.changeRate).toFixed(1) + " W" : "AC"
                            color: "#a6adc8"
                            font.pixelSize: Theme.fontSizeSmall
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }
                }
            }

            // --- Speaker Volume Slider ---
            Item {
                Layout.fillWidth: true
                implicitHeight: volRow.implicitHeight

                WheelHandler {
                    onWheel: event => {
                        if (!sink || !sink.audio || event.angleDelta.y === 0) return
                        let step = event.angleDelta.y > 0 ? 0.05 : -0.05
                        sink.audio.volume = Math.max(0, Math.min(1, sink.audio.volume + step))
                        event.accepted = true
                    }
                }

                RowLayout {
                    id: volRow
                    anchors.fill: parent
                    spacing: 8

                    Text {
                        text: (sink && sink.audio && sink.audio.muted) ? "󰝟" : "󰕾"
                        color: (sink && sink.audio && sink.audio.muted) ? "#f38ba8" : "#89b4fa"
                        font.pixelSize: Theme.fontSizeIcon
                        Layout.minimumWidth: 18
                        horizontalAlignment: Text.AlignHCenter

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (sink && sink.audio) sink.audio.muted = !sink.audio.muted
                            }
                        }
                    }

                    Rectangle {
                        id: volTrack
                        Layout.fillWidth: true
                        implicitHeight: 8
                        radius: 4
                        color: "#313244"

                        Rectangle {
                            width: (sink && sink.audio ? Math.max(0, Math.min(1, sink.audio.volume)) : 0) * parent.width
                            height: parent.height
                            radius: 4
                            color: (sink && sink.audio && sink.audio.muted) ? "#6c7086" : "#89b4fa"
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            function setVol(x) {
                                if (!sink || !sink.audio) return
                                sink.audio.volume = Math.max(0, Math.min(1, x / volTrack.width))
                            }
                            onPressed: m => setVol(m.x)
                            onPositionChanged: m => { if (pressed) setVol(m.x) }
                        }
                    }

                    Text {
                        text: (sink && sink.audio) ? Math.round(sink.audio.volume * 100) + "%" : "--"
                        color: "#cdd6f4"
                        font.pixelSize: Theme.fontSize
                        Layout.minimumWidth: 34
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }

            // --- Mic Volume Slider ---
            Item {
                Layout.fillWidth: true
                implicitHeight: micRow.implicitHeight

                WheelHandler {
                    onWheel: event => {
                        if (!source || !source.audio || event.angleDelta.y === 0) return
                        let step = event.angleDelta.y > 0 ? 0.05 : -0.05
                        source.audio.volume = Math.max(0, Math.min(1, source.audio.volume + step))
                        event.accepted = true
                    }
                }

                RowLayout {
                    id: micRow
                    anchors.fill: parent
                    spacing: 8

                    Text {
                        text: (source && source.audio && source.audio.muted) ? "󰍭" : "󰍬"
                        color: (source && source.audio && source.audio.muted) ? "#f38ba8" : "#94e2d5"
                        font.pixelSize: Theme.fontSizeIcon
                        Layout.minimumWidth: 18
                        horizontalAlignment: Text.AlignHCenter

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (source && source.audio) source.audio.muted = !source.audio.muted
                            }
                        }
                    }

                    Rectangle {
                        id: micTrack
                        Layout.fillWidth: true
                        implicitHeight: 8
                        radius: 4
                        color: "#313244"

                        Rectangle {
                            width: (source && source.audio ? Math.max(0, Math.min(1, source.audio.volume)) : 0) * parent.width
                            height: parent.height
                            radius: 4
                            color: (source && source.audio && source.audio.muted) ? "#6c7086" : "#94e2d5"
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            function setMicVol(x) {
                                if (!source || !source.audio) return
                                source.audio.volume = Math.max(0, Math.min(1, x / micTrack.width))
                            }
                            onPressed: m => setMicVol(m.x)
                            onPositionChanged: m => { if (pressed) setMicVol(m.x) }
                        }
                    }

                    Text {
                        text: (source && source.audio) ? Math.round(source.audio.volume * 100) + "%" : "--"
                        color: "#cdd6f4"
                        font.pixelSize: Theme.fontSize
                        Layout.minimumWidth: 34
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }

            // --- Brightness Slider ---
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: "󰃠"
                    color: "#f9e2af"
                    font.pixelSize: Theme.fontSizeIcon
                    Layout.minimumWidth: 18
                    horizontalAlignment: Text.AlignHCenter
                }

                Rectangle {
                    id: brightTrack
                    Layout.fillWidth: true
                    implicitHeight: 8
                    radius: 4
                    color: "#313244"

                    Rectangle {
                        width: (cc.brightness / 100) * parent.width
                        height: parent.height
                        radius: 4
                        color: "#f9e2af"
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        function updateBright(x) {
                            let pct = (x / brightTrack.width) * 100
                            cc.setBrightness(pct)
                        }
                        onPressed: m => updateBright(m.x)
                        onPositionChanged: m => { if (pressed) updateBright(m.x) }
                    }
                }

                Text {
                    text: cc.brightness + "%"
                    color: "#cdd6f4"
                    font.pixelSize: Theme.fontSize
                    Layout.minimumWidth: 34
                    horizontalAlignment: Text.AlignRight
                }
            }

            // --- Tab Bar (2 clean rows of 3) ---
            GridLayout {
                Layout.fillWidth: true
                columns: 3
                rowSpacing: 6
                columnSpacing: 6

                Repeater {
                    model: [
                        { id: "wifi", label: "󰤨  Wi-Fi" },
                        { id: "bluetooth", label: "󰂯  Bluetooth" },
                        { id: "audio", label: "󰓃  Outputs" },
                        { id: "inputs", label: "󰍬  Inputs" },
                        { id: "media", label: "󰎈  Media" },
                        { id: "clip", label: "󰅌  Clip (" + cc.clipboardHistory.length + ")" }
                    ]

                    Rectangle {
                        required property var modelData
                        property bool active: cc.activeTab === modelData.id
                        Layout.fillWidth: true
                        implicitHeight: 28
                        radius: 7
                        color: active ? "#45475a" : "#252536"

                        Text {
                            anchors.centerIn: parent
                            text: modelData.label
                            color: active ? "#cdd6f4" : "#a6adc8"
                            font.pixelSize: Theme.fontSizeSecondary
                            font.bold: active
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cc.activeTab = modelData.id
                        }
                    }
                }
            }

            // --- TAB 1: Native Wi-Fi ---
            ColumnLayout {
                visible: cc.activeTab === "wifi"
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: {
                            if (!Networking.wifiEnabled) return "Wi-Fi is turned off"
                            if (cc.wifiScanning) return "Scanning networks..."
                            let n = (cc.wifiDevice && cc.wifiDevice.networks) ? cc.wifiDevice.networks.values.length : 0
                            return n + (n === 1 ? " network" : " networks")
                        }
                        color: "#a6adc8"
                        font.pixelSize: Theme.fontSizeSecondary
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        implicitWidth: 74
                        implicitHeight: 24
                        radius: 6
                        color: "#313244"
                        opacity: Networking.wifiEnabled ? 1.0 : 0.45

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 4
                            Text {
                                text: "󰑐"
                                color: "#89b4fa"
                                font.pixelSize: Theme.fontSize
                                RotationAnimation on rotation {
                                    running: cc.wifiScanning
                                    from: 0
                                    to: 360
                                    duration: 900
                                    loops: Animation.Infinite
                                }
                            }
                            Text {
                                text: cc.wifiScanning ? "Scanning" : "Refresh"
                                color: "#cdd6f4"
                                font.pixelSize: Theme.fontSizeSecondary
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: Networking.wifiEnabled
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: cc.triggerWifiRescan()
                        }
                    }
                }

                RowLayout {
                    visible: cc.selectedNetwork !== null
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 28
                        radius: 6
                        color: "#313244"
                        border.color: "#89b4fa"
                        border.width: 1

                        TextInput {
                            id: pskInput
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            verticalAlignment: Text.AlignVCenter
                            color: "#cdd6f4"
                            font.pixelSize: Theme.fontSize
                            echoMode: TextInput.Password
                            clip: true

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: cc.selectedNetwork ? "Password for " + cc.selectedNetwork.name : ""
                                color: "#6c7086"
                                font.pixelSize: Theme.fontSizeSecondary
                                visible: pskInput.text === ""
                            }

                            Keys.onReturnPressed: {
                                if (cc.selectedNetwork && pskInput.text.length > 0) {
                                    let net = cc.selectedNetwork
                                    let psk = pskInput.text
                                    pskInput.text = ""
                                    cc.selectedNetwork = null
                                    cc.startWifiConnect(net, psk)
                                }
                            }
                            Keys.onEscapePressed: {
                                pskInput.text = ""
                                cc.selectedNetwork = null
                            }
                        }
                    }

                    Rectangle {
                        implicitWidth: 56
                        implicitHeight: 28
                        radius: 6
                        color: "#89b4fa"
                        Text {
                            anchors.centerIn: parent
                            text: "Join"
                            color: "#11111b"
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (cc.selectedNetwork && pskInput.text.length > 0) {
                                    let net = cc.selectedNetwork
                                    let psk = pskInput.text
                                    pskInput.text = ""
                                    cc.selectedNetwork = null
                                    cc.startWifiConnect(net, psk)
                                }
                            }
                        }
                    }
                }

                Text {
                    visible: cc.wifiError !== ""
                    text: cc.wifiError
                    color: "#f38ba8"
                    font.pixelSize: Theme.fontSizeSecondary
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                ListView {
                    Layout.fillWidth: true
                    implicitHeight: Math.min(200, contentHeight)
                    clip: true
                    spacing: 4
                    model: cc.wifiDevice ? cc.wifiDevice.networks : []

                    delegate: Rectangle {
                        id: netDelegate
                        required property var modelData
                        property bool isConnected: modelData.connected
                        property bool isConnecting: modelData.state === NetworkState.Connecting
                            || (cc.connectingNetworkName !== "" && cc.connectingNetworkName === modelData.name && !modelData.connected)
                        property bool isDisconnecting: modelData.state === NetworkState.Disconnecting

                        width: ListView.view.width
                        height: 32
                        radius: 6
                        color: isConnected ? "#45475a" : (isConnecting ? "#313244" : "#252536")
                        border.color: isConnecting ? "#89b4fa" : "transparent"
                        border.width: isConnecting ? 1 : 0

                        Connections {
                            target: netDelegate.modelData
                            function onConnectedChanged() {
                                if (netDelegate.modelData.connected && cc.connectingNetworkName === netDelegate.modelData.name) {
                                    cc.connectingNetworkName = ""
                                    cc.wifiError = ""
                                    wifiConnectTimer.stop()
                                }
                            }
                            function onStateChanged() {
                                if (cc.connectingNetworkName !== netDelegate.modelData.name) return
                                if (netDelegate.modelData.state === NetworkState.Connected) {
                                    cc.connectingNetworkName = ""
                                    cc.wifiError = ""
                                    wifiConnectTimer.stop()
                                } else if (netDelegate.modelData.state === NetworkState.Connecting) {
                                    cc.wifiError = ""
                                } else if (netDelegate.modelData.state === NetworkState.Disconnected && !netDelegate.modelData.stateChanging) {
                                    cc.connectingNetworkName = ""
                                    wifiConnectTimer.stop()
                                    cc.wifiError = "Could not connect to " + netDelegate.modelData.name
                                }
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            Rectangle {
                                visible: netDelegate.isConnecting
                                Layout.preferredWidth: 8
                                Layout.preferredHeight: 8
                                radius: 4
                                color: "#89b4fa"

                                SequentialAnimation on opacity {
                                    running: netDelegate.isConnecting
                                    loops: Animation.Infinite
                                    NumberAnimation { from: 1.0; to: 0.25; duration: 500 }
                                    NumberAnimation { from: 0.25; to: 1.0; duration: 500 }
                                }
                            }

                            Text {
                                text: (netDelegate.isConnected ? "󰄬 " : "") + netDelegate.modelData.name
                                color: netDelegate.isConnected ? "#a6e3a1" : (netDelegate.isConnecting ? "#89b4fa" : "#cdd6f4")
                                font.pixelSize: Theme.fontSize
                                font.bold: netDelegate.isConnected || netDelegate.isConnecting
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: netDelegate.isConnecting
                                    ? "Connecting..."
                                    : (netDelegate.isDisconnecting
                                        ? "Disconnecting..."
                                        : (netDelegate.modelData.signalStrength !== undefined
                                            ? Math.round(netDelegate.modelData.signalStrength * 100) + "%"
                                            : ""))
                                color: netDelegate.isConnecting
                                    ? "#89b4fa"
                                    : (netDelegate.isDisconnecting ? "#f9e2af" : "#a6adc8")
                                font.pixelSize: Theme.fontSizeSecondary
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: (netDelegate.isConnecting || netDelegate.isDisconnecting) ? Qt.ArrowCursor : Qt.PointingHandCursor
                            onClicked: {
                                if (netDelegate.isConnecting || netDelegate.isDisconnecting) return
                                if (netDelegate.modelData.connected) {
                                    cc.connectingNetworkName = ""
                                    cc.wifiError = ""
                                    wifiConnectTimer.stop()
                                    netDelegate.modelData.disconnect()
                                } else if (netDelegate.modelData.known) {
                                    cc.selectedNetwork = null
                                    cc.startWifiConnect(netDelegate.modelData, null)
                                } else {
                                    cc.wifiError = ""
                                    cc.selectedNetwork = netDelegate.modelData
                                    pskInput.forceActiveFocus()
                                }
                            }
                        }
                    }
                }
            }

            // --- TAB 2: Native Bluetooth ---
            ColumnLayout {
                visible: cc.activeTab === "bluetooth"
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: {
                            if (!cc.btAdapter) return "No Bluetooth adapter"
                            if (cc.btAdapter.state === BluetoothAdapterState.Blocked) return "Bluetooth is blocked"
                            if (!cc.btAdapter.enabled) return "Bluetooth is turned off"
                            if (cc.btAdapter.discovering) return "Scanning devices..."
                            let n = cc.btDevicesSorted.length
                            return n + (n === 1 ? " device" : " devices")
                        }
                        color: "#a6adc8"
                        font.pixelSize: Theme.fontSizeSecondary
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        implicitWidth: 74
                        implicitHeight: 24
                        radius: 6
                        color: "#313244"
                        opacity: (cc.btAdapter && cc.btAdapter.enabled) ? 1.0 : 0.45

                        RowLayout {
                            anchors.centerIn: parent
                            spacing: 4
                            Text {
                                text: "󰑐"
                                color: "#cba6f7"
                                font.pixelSize: Theme.fontSize
                                RotationAnimation on rotation {
                                    running: cc.btAdapter !== null && cc.btAdapter.discovering
                                    from: 0
                                    to: 360
                                    duration: 900
                                    loops: Animation.Infinite
                                }
                            }
                            Text {
                                text: (cc.btAdapter && cc.btAdapter.discovering) ? "Stop" : "Scan"
                                color: "#cdd6f4"
                                font.pixelSize: Theme.fontSizeSecondary
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: cc.btAdapter !== null && cc.btAdapter.enabled
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: cc.toggleBtScan()
                        }
                    }
                }

                Rectangle {
                    visible: cc.btAdapter !== null && !cc.btAdapter.enabled
                    Layout.fillWidth: true
                    implicitHeight: 34
                    radius: 6
                    color: "#252536"

                    Text {
                        anchors.centerIn: parent
                        text: cc.btAdapter && cc.btAdapter.state === BluetoothAdapterState.Blocked
                            ? "Unblock & enable Bluetooth"
                            : "Turn on Bluetooth"
                        color: "#cba6f7"
                        font.pixelSize: Theme.fontSize
                        font.bold: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cc.toggleBluetooth()
                    }
                }

                ListView {
                    visible: cc.btAdapter !== null && cc.btAdapter.enabled
                    Layout.fillWidth: true
                    implicitHeight: Math.min(200, contentHeight)
                    clip: true
                    spacing: 4
                    model: cc.btDevicesSorted

                    delegate: Rectangle {
                        id: btDelegate
                        required property var modelData
                        property bool isConnected: modelData.connected
                        property bool isBusy: modelData.state === BluetoothDeviceState.Connecting
                            || modelData.state === BluetoothDeviceState.Disconnecting
                        width: ListView.view.width
                        height: 36
                        radius: 6
                        color: isConnected ? "#45475a" : "#252536"
                        border.color: isBusy ? "#cba6f7" : "transparent"
                        border.width: isBusy ? 1 : 0

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 6

                            Text {
                                text: btDelegate.isConnected ? "󰂱" : (btDelegate.modelData.paired ? "󰂯" : "󰂲")
                                color: btDelegate.isConnected ? "#a6e3a1" : (btDelegate.modelData.paired ? "#cba6f7" : "#6c7086")
                                font.pixelSize: Theme.fontSizeIcon - 2
                            }

                            Text {
                                text: btDelegate.modelData.deviceName || btDelegate.modelData.name || btDelegate.modelData.address
                                color: btDelegate.isConnected ? "#a6e3a1" : "#cdd6f4"
                                font.pixelSize: Theme.fontSize
                                font.bold: btDelegate.isConnected
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                visible: btDelegate.modelData.batteryAvailable && btDelegate.isConnected
                                text: Math.round(btDelegate.modelData.battery * 100) + "%"
                                color: "#a6e3a1"
                                font.pixelSize: Theme.fontSizeSmall
                            }

                            Text {
                                text: {
                                    if (btDelegate.modelData.state === BluetoothDeviceState.Connecting) return "Connecting..."
                                    if (btDelegate.modelData.state === BluetoothDeviceState.Disconnecting) return "Disconnecting..."
                                    if (btDelegate.isConnected) return "Connected"
                                    if (btDelegate.modelData.paired) return "Paired"
                                    return "Pair"
                                }
                                color: {
                                    if (btDelegate.isBusy) return "#cba6f7"
                                    if (btDelegate.isConnected) return "#a6e3a1"
                                    return "#a6adc8"
                                }
                                font.pixelSize: Theme.fontSizeSmall
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: btDelegate.isBusy ? Qt.ArrowCursor : Qt.PointingHandCursor
                            onClicked: {
                                if (btDelegate.isBusy) return
                                if (btDelegate.modelData.connected) {
                                    btDelegate.modelData.disconnect()
                                } else if (btDelegate.modelData.paired) {
                                    btDelegate.modelData.connect()
                                } else {
                                    btDelegate.modelData.pair()
                                }
                            }
                        }
                    }
                }
            }

            // --- TAB 3: Audio Outputs ---
            ColumnLayout {
                visible: cc.activeTab === "audio"
                Layout.fillWidth: true
                spacing: 4

                ListView {
                    Layout.fillWidth: true
                    implicitHeight: Math.min(200, Math.max(32, contentHeight))
                    clip: true
                    spacing: 4
                    model: cc.sinks

                    delegate: Rectangle {
                        required property var modelData
                        property bool isDefault: cc.sink && modelData.id === cc.sink.id
                        width: ListView.view.width
                        height: 32
                        radius: 6
                        color: isDefault ? "#45475a" : "#252536"

                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: Text.AlignVCenter
                            text: (isDefault ? "󰄬 " : "󰝦 ") + (modelData.nickname || modelData.description || modelData.name)
                            color: isDefault ? "#a6e3a1" : "#cdd6f4"
                            font.pixelSize: Theme.fontSize
                            elide: Text.ElideRight
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Pipewire.preferredDefaultAudioSink = modelData
                        }
                    }
                }
            }

            // --- TAB 4: Audio Inputs ---
            ColumnLayout {
                visible: cc.activeTab === "inputs"
                Layout.fillWidth: true
                spacing: 4

                Text {
                    visible: cc.sources.length === 0
                    text: "No audio input devices found"
                    color: "#a6adc8"
                    font.pixelSize: Theme.fontSizeSecondary
                }

                ListView {
                    visible: cc.sources.length > 0
                    Layout.fillWidth: true
                    implicitHeight: Math.min(200, contentHeight)
                    clip: true
                    spacing: 4
                    model: cc.sources

                    delegate: Rectangle {
                        required property var modelData
                        property bool isDefault: cc.source && modelData.id === cc.source.id
                        width: ListView.view.width
                        height: 32
                        radius: 6
                        color: isDefault ? "#45475a" : "#252536"

                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: Text.AlignVCenter
                            text: (isDefault ? "󰄬 " : "󰍬 ") + (modelData.nickname || modelData.description || modelData.name)
                            color: isDefault ? "#94e2d5" : "#cdd6f4"
                            font.pixelSize: Theme.fontSize
                            elide: Text.ElideRight
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Pipewire.preferredDefaultAudioSource = modelData
                        }
                    }
                }
            }

            // --- TAB 5: Media Controls (MPRIS) ---
            ColumnLayout {
                visible: cc.activeTab === "media"
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    visible: cc.activePlayer === null
                    Layout.fillWidth: true
                    implicitHeight: 68
                    radius: 8
                    color: "#252536"

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 4
                        Text {
                            text: "󰎈"
                            color: "#6c7086"
                            font.pixelSize: Theme.fontSizeIcon + 4
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: "Nothing playing"
                            color: "#a6adc8"
                            font.pixelSize: Theme.fontSize
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }
                }

                Rectangle {
                    visible: cc.activePlayer !== null
                    Layout.fillWidth: true
                    implicitHeight: mediaInner.implicitHeight + 20
                    radius: 8
                    color: "#252536"

                    ColumnLayout {
                        id: mediaInner
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 8

                        // Player switcher when multiple MPRIS players are active
                        RowLayout {
                            visible: cc.mediaPlayers.length > 1
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                text: cc.activePlayer ? (cc.activePlayer.identity || "Player") : ""
                                color: "#a6adc8"
                                font.pixelSize: Theme.fontSizeSmall
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                implicitWidth: 20
                                implicitHeight: 18
                                radius: 4
                                color: "#313244"
                                Text {
                                    anchors.centerIn: parent
                                    text: "‹"
                                    color: "#cdd6f4"
                                    font.pixelSize: Theme.fontSize
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        let len = cc.mediaPlayers.length
                                        if (len > 0) cc.mediaPlayerIndex = (cc.mediaPlayerIndex - 1 + len) % len
                                    }
                                }
                            }

                            Rectangle {
                                implicitWidth: 20
                                implicitHeight: 18
                                radius: 4
                                color: "#313244"
                                Text {
                                    anchors.centerIn: parent
                                    text: "›"
                                    color: "#cdd6f4"
                                    font.pixelSize: Theme.fontSize
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        let len = cc.mediaPlayers.length
                                        if (len > 0) cc.mediaPlayerIndex = (cc.mediaPlayerIndex + 1) % len
                                    }
                                }
                            }
                        }

                        // Album art + Track info
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Rectangle {
                                Layout.preferredWidth: 52
                                Layout.preferredHeight: 52
                                radius: 8
                                color: "#313244"
                                clip: true

                                Image {
                                    id: albumArt
                                    anchors.fill: parent
                                    source: (cc.activePlayer && cc.activePlayer.trackArtUrl) ? cc.activePlayer.trackArtUrl : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    visible: status === Image.Ready
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰎈"
                                    color: "#89b4fa"
                                    font.pixelSize: Theme.fontSizeIcon + 6
                                    visible: albumArt.status !== Image.Ready
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Text {
                                    text: (cc.activePlayer && cc.activePlayer.trackTitle) ? cc.activePlayer.trackTitle : "Unknown title"
                                    color: "#cdd6f4"
                                    font.pixelSize: Theme.fontSizeTitle
                                    font.bold: true
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: {
                                        if (!cc.activePlayer) return ""
                                        let artist = cc.activePlayer.trackArtist || ""
                                        let album = cc.activePlayer.trackAlbum || ""
                                        if (artist && album) return artist + " • " + album
                                        return artist || album || (cc.activePlayer.identity || "")
                                    }
                                    color: "#a6adc8"
                                    font.pixelSize: Theme.fontSizeSecondary
                                    elide: Text.ElideRight
                                    Layout.fillWidth: true
                                }
                            }
                        }

                        // Progress bar
                        ColumnLayout {
                            visible: cc.activePlayer !== null && cc.activePlayer.lengthSupported && cc.activePlayer.length > 0
                            Layout.fillWidth: true
                            spacing: 3

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 5
                                radius: 3
                                color: "#313244"

                                Rectangle {
                                    width: {
                                        if (!cc.activePlayer || cc.activePlayer.length <= 0) return 0
                                        let ratio = Math.max(0, Math.min(1, cc.mediaPosition / cc.activePlayer.length))
                                        return ratio * parent.width
                                    }
                                    height: parent.height
                                    radius: 3
                                    color: "#89b4fa"
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    text: cc.formatTime(cc.mediaPosition)
                                    color: "#a6adc8"
                                    font.pixelSize: Theme.fontSizeSmall
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: cc.activePlayer ? cc.formatTime(cc.activePlayer.length) : "0:00"
                                    color: "#a6adc8"
                                    font.pixelSize: Theme.fontSizeSmall
                                }
                            }
                        }

                        // Transport controls
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 14

                            Rectangle {
                                implicitWidth: 34
                                implicitHeight: 30
                                radius: 8
                                color: "#313244"
                                opacity: (cc.activePlayer && cc.activePlayer.canGoPrevious) ? 1.0 : 0.4

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰒮"
                                    color: "#cdd6f4"
                                    font.pixelSize: Theme.fontSizeIcon
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    enabled: cc.activePlayer !== null && cc.activePlayer.canGoPrevious
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: cc.activePlayer.previous()
                                }
                            }

                            Rectangle {
                                implicitWidth: 42
                                implicitHeight: 34
                                radius: 9
                                color: "#89b4fa"
                                opacity: (cc.activePlayer && (cc.activePlayer.canTogglePlaying || cc.activePlayer.canPlay || cc.activePlayer.canPause)) ? 1.0 : 0.4

                                Text {
                                    anchors.centerIn: parent
                                    text: (cc.activePlayer && cc.activePlayer.isPlaying) ? "󰏤" : "󰐊"
                                    color: "#11111b"
                                    font.pixelSize: Theme.fontSizeIcon + 2
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    enabled: cc.activePlayer !== null
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (cc.activePlayer.canTogglePlaying) {
                                            cc.activePlayer.togglePlaying()
                                        } else if (cc.activePlayer.isPlaying && cc.activePlayer.canPause) {
                                            cc.activePlayer.pause()
                                        } else if (cc.activePlayer.canPlay) {
                                            cc.activePlayer.play()
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                implicitWidth: 34
                                implicitHeight: 30
                                radius: 8
                                color: "#313244"
                                opacity: (cc.activePlayer && cc.activePlayer.canGoNext) ? 1.0 : 0.4

                                Text {
                                    anchors.centerIn: parent
                                    text: "󰒭"
                                    color: "#cdd6f4"
                                    font.pixelSize: Theme.fontSizeIcon
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    enabled: cc.activePlayer !== null && cc.activePlayer.canGoNext
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: cc.activePlayer.next()
                                }
                            }
                        }
                    }
                }
            }

            // --- TAB 6: Clipboard History (Text + Images) ---
            ColumnLayout {
                visible: cc.activeTab === "clip"
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: cc.clipboardHistory.length === 0 ? "Nothing copied yet" : "Click to copy"
                        color: "#a6adc8"
                        font.pixelSize: Theme.fontSizeSecondary
                        Layout.fillWidth: true
                    }
                    Rectangle {
                        visible: cc.clipboardHistory.length > 0
                        implicitWidth: 60
                        implicitHeight: 22
                        radius: 5
                        color: "#313244"
                        Text {
                            anchors.centerIn: parent
                            text: "Clear"
                            color: "#f38ba8"
                            font.pixelSize: Theme.fontSizeSecondary
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cc.clearClipboard()
                        }
                    }
                }

                ListView {
                    Layout.fillWidth: true
                    implicitHeight: Math.min(220, contentHeight)
                    clip: true
                    spacing: 4
                    model: cc.clipboardHistory

                    delegate: Rectangle {
                        id: clipDelegate
                        required property var modelData
                        required property int index
                        property bool isImg: cc.isClipImage(modelData)
                        width: ListView.view.width
                        height: isImg ? 60 : 32
                        radius: 6
                        color: "#252536"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: clipDelegate.isImg ? 6 : 10
                            anchors.rightMargin: 6
                            spacing: 8

                            // Image thumbnail preview
                            Rectangle {
                                visible: clipDelegate.isImg
                                Layout.preferredWidth: 72
                                Layout.preferredHeight: 48
                                radius: 5
                                color: "#313244"
                                clip: true

                                Image {
                                    id: clipThumb
                                    anchors.fill: parent
                                    source: clipDelegate.isImg ? ("file://" + clipDelegate.modelData.path) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    sourceSize.width: 144
                                    sourceSize.height: 96
                                    visible: status === Image.Ready
                                }

                                Text {
                                    anchors.centerIn: parent
                                    text: clipThumb.status === Image.Error ? "󰋩" : "󰋸"
                                    color: "#6c7086"
                                    font.pixelSize: Theme.fontSizeIcon + 2
                                    visible: clipThumb.status !== Image.Ready
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: cc.copyItem(clipDelegate.modelData)
                                }
                            }

                            // Image metadata / click target
                            Item {
                                visible: clipDelegate.isImg
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                ColumnLayout {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 3

                                    Text {
                                        text: (clipDelegate.modelData && clipDelegate.modelData.label)
                                            ? clipDelegate.modelData.label
                                            : "Image"
                                        color: "#cdd6f4"
                                        font.pixelSize: Theme.fontSize
                                        font.bold: true
                                        elide: Text.ElideRight
                                        Layout.fillWidth: true
                                    }

                                    Rectangle {
                                        implicitWidth: badgeText.implicitWidth + 10
                                        implicitHeight: 16
                                        radius: 4
                                        color: "#313244"

                                        Text {
                                            id: badgeText
                                            anchors.centerIn: parent
                                            text: clipThumb.status === Image.Error
                                                ? "MISSING"
                                                : cc.clipImageBadge(clipDelegate.modelData)
                                            color: clipThumb.status === Image.Error ? "#f38ba8" : "#89b4fa"
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.bold: true
                                        }
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: cc.copyItem(clipDelegate.modelData)
                                }
                            }

                            // Text entry
                            Text {
                                visible: !clipDelegate.isImg
                                text: cc.clipText(clipDelegate.modelData).replace(/\s+/g, " ").trim()
                                color: "#cdd6f4"
                                font.pixelSize: Theme.fontSize
                                elide: Text.ElideRight
                                Layout.fillWidth: true

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: cc.copyItem(clipDelegate.modelData)
                                }
                            }

                            Rectangle {
                                implicitWidth: 20
                                implicitHeight: 20
                                radius: 4
                                color: "#313244"
                                Text {
                                    anchors.centerIn: parent
                                    text: "×"
                                    color: "#f38ba8"
                                    font.pixelSize: Theme.fontSize
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: cc.deleteClipItem(clipDelegate.index)
                                }
                            }
                        }
                    }
                }
            }

            // --- Divider ---
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 1
                color: "#313244"
            }

            // --- Power Menu (4 buttons: Logout, Suspend, Reboot, Shutdown) ---
            RowLayout {
                visible: cc.pendingPower === ""
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: [
                        { id: "logout", label: "󰍃  Logout", accent: "#cba6f7" },
                        { id: "suspend", label: "󰤄  Suspend", accent: "#89b4fa" },
                        { id: "reboot", label: "󰜉  Reboot", accent: "#f9e2af" },
                        { id: "poweroff", label: "󰐥  Shutdown", accent: "#f38ba8" }
                    ]

                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 32
                        radius: 8
                        color: "#252536"

                        Text {
                            anchors.centerIn: parent
                            text: modelData.label
                            color: modelData.accent
                            font.pixelSize: Theme.fontSizeSecondary
                            font.bold: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cc.pendingPower = modelData.id
                        }
                    }
                }
            }

            // --- Power Confirmation Bar ---
            RowLayout {
                visible: cc.pendingPower !== ""
                Layout.fillWidth: true
                spacing: 8

                Text {
                    text: "Confirm " + cc.pendingPower + "?"
                    color: "#f38ba8"
                    font.pixelSize: Theme.fontSize
                    font.bold: true
                    Layout.fillWidth: true
                }

                Rectangle {
                    implicitWidth: 64
                    implicitHeight: 28
                    radius: 6
                    color: "#313244"
                    Text {
                        anchors.centerIn: parent
                        text: "Cancel"
                        color: "#cdd6f4"
                        font.pixelSize: Theme.fontSize
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cc.pendingPower = ""
                    }
                }

                Rectangle {
                    implicitWidth: 64
                    implicitHeight: 28
                    radius: 6
                    color: "#f38ba8"
                    Text {
                        anchors.centerIn: parent
                        text: "Yes"
                        color: "#11111b"
                        font.pixelSize: Theme.fontSize
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cc.runPowerAction(cc.pendingPower)
                    }
                }
            }
        }
    }
}
