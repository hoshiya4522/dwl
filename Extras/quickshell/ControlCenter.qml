import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Networking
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

    property int brightness: 50
    property string pendingPower: "" // "", "suspend", "reboot", "poweroff"

    signal closeRequested()
    signal copyItem(string text)
    signal deleteClipItem(int index)
    signal clearClipboard()

    property var sink: Pipewire.defaultAudioSink
    property var sinks: Pipewire.nodes.values.filter(n => n && n.isSink && !n.isStream && n.audio !== null)
    property var bat: UPower.displayDevice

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

    function setBrightness(pct) {
        let clamped = Math.max(5, Math.min(100, Math.round(pct)))
        cc.brightness = clamped
        Quickshell.execDetached(["brightnessctl", "set", clamped + "%"])
    }

    function runPowerAction(action) {
        cc.pendingPower = ""
        cc.closeRequested()
        Quickshell.execDetached(["systemctl", action])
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
        } else {
            selectedNetwork = null
            connectingNetworkName = ""
            wifiError = ""
            wifiConnectTimer.stop()
            pendingPower = ""
        }
    }

    onActiveTabChanged: {
        if (wifiDevice) wifiDevice.scannerEnabled = open && activeTab === "wifi"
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

        width: 350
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
            spacing: 12

            // --- Quick Toggle Tiles ---
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                // Wi-Fi Tile
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 50
                    radius: 10
                    color: Networking.wifiEnabled ? "#89b4fa" : "#252536"

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2
                        Text {
                            text: Networking.wifiEnabled ? "󰤨  Wi-Fi" : "󰤭  Wi-Fi"
                            color: Networking.wifiEnabled ? "#11111b" : "#cdd6f4"
                            font.pixelSize: 13
                            font.bold: true
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: Networking.wifiEnabled ? "On" : "Off"
                            color: Networking.wifiEnabled ? "#1e1e2e" : "#a6adc8"
                            font.pixelSize: 11
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
                    }
                }

                // Sound Mute Tile
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 50
                    radius: 10
                    property bool muted: sink && sink.audio && sink.audio.muted
                    color: muted ? "#f38ba8" : "#252536"

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2
                        Text {
                            text: parent.parent.muted ? "󰝟  Muted" : "󰕾  Sound"
                            color: parent.parent.muted ? "#11111b" : "#cdd6f4"
                            font.pixelSize: 13
                            font.bold: true
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: (sink && sink.audio) ? Math.round(sink.audio.volume * 100) + "%" : "--"
                            color: parent.parent.muted ? "#1e1e2e" : "#a6adc8"
                            font.pixelSize: 11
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

                // Battery Info Tile
                Rectangle {
                    visible: bat && bat.ready
                    Layout.fillWidth: true
                    implicitHeight: 50
                    radius: 10
                    color: "#252536"

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 2
                        Text {
                            text: (bat && bat.state === UPowerDeviceState.Charging ? "󰂄 " : "󰁹 ") + (bat ? Math.round(bat.percentage * 100) + "%" : "--")
                            color: "#a6e3a1"
                            font.pixelSize: 13
                            font.bold: true
                            Layout.alignment: Qt.AlignHCenter
                        }
                        Text {
                            text: bat ? Math.abs(bat.changeRate).toFixed(1) + " W" : ""
                            color: "#a6adc8"
                            font.pixelSize: 11
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }
                }
            }

            // --- Volume Slider ---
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
                        color: "#a6adc8"
                        font.pixelSize: 15
                        Layout.minimumWidth: 18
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
                        font.pixelSize: 12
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
                    font.pixelSize: 15
                    Layout.minimumWidth: 18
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
                    font.pixelSize: 12
                    Layout.minimumWidth: 34
                    horizontalAlignment: Text.AlignRight
                }
            }

            // --- Tab Bar ---
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: [
                        { id: "wifi", label: "󰤨 Wi-Fi" },
                        { id: "audio", label: "󰓃 Outputs" },
                        { id: "clip", label: "󰅌 Clip (" + cc.clipboardHistory.length + ")" }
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
                            font.pixelSize: 12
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
                            font.pixelSize: 12
                            echoMode: TextInput.Password
                            clip: true

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                text: cc.selectedNetwork ? "Password for " + cc.selectedNetwork.name : ""
                                color: "#6c7086"
                                font.pixelSize: 11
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
                        implicitWidth: 64
                        implicitHeight: 28
                        radius: 6
                        color: "#89b4fa"
                        Text {
                            anchors.centerIn: parent
                            text: "Join"
                            color: "#11111b"
                            font.pixelSize: 12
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
                    font.pixelSize: 11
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
                                font.pixelSize: 12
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
                                font.pixelSize: 11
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

            // --- TAB 2: Native Audio Outputs ---
            ColumnLayout {
                visible: cc.activeTab === "audio"
                Layout.fillWidth: true
                spacing: 4

                Repeater {
                    model: cc.sinks
                    Rectangle {
                        required property var modelData
                        property bool isDefault: cc.sink && modelData.id === cc.sink.id
                        Layout.fillWidth: true
                        implicitHeight: 32
                        radius: 6
                        color: isDefault ? "#45475a" : "#252536"

                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: Text.AlignVCenter
                            text: (isDefault ? "󰄬 " : "󰝦 ") + (modelData.nickname || modelData.description || modelData.name)
                            color: isDefault ? "#a6e3a1" : "#cdd6f4"
                            font.pixelSize: 12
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

            // --- TAB 3: Clipboard History ---
            ColumnLayout {
                visible: cc.activeTab === "clip"
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: cc.clipboardHistory.length === 0 ? "Nothing copied yet" : "Click to copy"
                        color: "#a6adc8"
                        font.pixelSize: 11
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
                            font.pixelSize: 11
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
                    implicitHeight: Math.min(200, contentHeight)
                    clip: true
                    spacing: 4
                    model: cc.clipboardHistory

                    delegate: Rectangle {
                        required property string modelData
                        required property int index
                        width: ListView.view.width
                        height: 32
                        radius: 6
                        color: "#252536"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 6
                            spacing: 6

                            Text {
                                text: modelData.replace(/\s+/g, " ").trim()
                                color: "#cdd6f4"
                                font.pixelSize: 12
                                elide: Text.ElideRight
                                Layout.fillWidth: true

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: cc.copyItem(modelData)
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
                                    font.pixelSize: 12
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: cc.deleteClipItem(index)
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

            // --- Power Menu ---
            RowLayout {
                visible: cc.pendingPower === ""
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                    model: [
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
                            font.pixelSize: 12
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
                    font.pixelSize: 12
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
                        font.pixelSize: 12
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
                        font.pixelSize: 12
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
