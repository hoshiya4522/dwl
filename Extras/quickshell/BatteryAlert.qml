import Quickshell
import Quickshell.Wayland
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: battAlert

    property var bat: UPower.displayDevice
    readonly property int pct: (bat && bat.percentage !== undefined) ? Math.round(bat.percentage * 100) : 100
    readonly property bool isDischarging: bat !== null && (
        bat.state === UPowerDeviceState.Discharging ||
        bat.state === UPowerDeviceState.PendingDischarge
    )
    readonly property bool isChargingOrFull: bat !== null && (
        bat.state === UPowerDeviceState.Charging ||
        bat.state === UPowerDeviceState.FullyCharged ||
        bat.state === UPowerDeviceState.PendingCharge
    )

    // Threshold tracking (reset automatically when plugged in)
    property bool notified20: false
    property bool notified15: false
    property bool notified10: false
    property bool notified5: false
    property bool bannerDismissed: false

    // Wait briefly after shell startup before alerting
    property bool ready: false
    Timer {
        interval: 2500
        running: true
        repeat: false
        onTriggered: {
            battAlert.ready = true
            battAlert.checkBattery()
        }
    }

    // Repeating reminder timer when battery is critically low (<= 10%)
    Timer {
        id: repeatTimer
        interval: battAlert.pct <= 5 ? 60000 : 120000
        running: battAlert.ready && battAlert.isDischarging && battAlert.pct <= 10
        repeat: true
        onTriggered: {
            battAlert.bannerDismissed = false
            battAlert.sendNotif(
                "critical",
                battAlert.pct <= 5 ? "Battery Critical — " + battAlert.pct + "%" : "Still Unplugged — " + battAlert.pct + "%",
                battAlert.pct <= 5 ? "Plug in your charger right now!" : "Battery is still draining. Plug in your charger."
            )
            Quickshell.execDetached(["pw-play", "/usr/share/sounds/ocean/stereo/battery-low.oga"])
        }
    }

    function sendNotif(urgency, title, body) {
        Quickshell.execDetached([
            "notify-send",
            "-u", urgency,
            "-a", "Battery",
            "-i", urgency === "critical" ? "battery-caution" : "battery-low",
            title,
            body
        ])
    }

    function resetFlags() {
        battAlert.notified20 = false
        battAlert.notified15 = false
        battAlert.notified10 = false
        battAlert.notified5 = false
        battAlert.bannerDismissed = false
    }

    function checkBattery() {
        if (!battAlert.ready || !battAlert.bat) return

        // Reset everything as soon as charger is connected
        if (battAlert.isChargingOrFull) {
            battAlert.resetFlags()
            return
        }

        if (!battAlert.isDischarging) return

        let p = battAlert.pct
        if (p <= 5 && !battAlert.notified5) {
            battAlert.notified5 = true
            battAlert.notified10 = true
            battAlert.notified15 = true
            battAlert.notified20 = true
            battAlert.bannerDismissed = false
            battAlert.sendNotif("critical", "Battery Critical — " + p + "%", "Plug in your charger right now!")
            Quickshell.execDetached(["pw-play", "/usr/share/sounds/ocean/stereo/battery-low.oga"])
        } else if (p <= 10 && !battAlert.notified10) {
            battAlert.notified10 = true
            battAlert.notified15 = true
            battAlert.notified20 = true
            battAlert.bannerDismissed = false
            battAlert.sendNotif("critical", "Battery Very Low — " + p + "%", "Plug in your charger. Reminding every 2 min until plugged in.")
            Quickshell.execDetached(["pw-play", "/usr/share/sounds/ocean/stereo/battery-low.oga"])
        } else if (p <= 15 && !battAlert.notified15) {
            battAlert.notified15 = true
            battAlert.notified20 = true
            battAlert.sendNotif("critical", "Battery Low — " + p + "%", "Please plug in your charger soon.")
        } else if (p <= 20 && !battAlert.notified20) {
            battAlert.notified20 = true
            battAlert.sendNotif("normal", "Battery Low — " + p + "%", "Plug in your charger when you get a chance.")
        }
    }

    onPctChanged: battAlert.checkBattery()
    onIsDischargingChanged: battAlert.checkBattery()
    onIsChargingOrFullChanged: battAlert.checkBattery()

    // --- Persistent compact banner when discharging at <= 10% ---
    readonly property bool showBanner: battAlert.ready && battAlert.isDischarging && battAlert.pct <= 10 && !battAlert.bannerDismissed
    readonly property bool isEmergency: battAlert.pct <= 5
    readonly property color accentColor: isEmergency ? "#f38ba8" : "#fab387"

    property real pulse: 0.0
    SequentialAnimation on pulse {
        running: battAlert.showBanner
        loops: Animation.Infinite
        NumberAnimation { from: 0.0; to: 1.0; duration: 700; easing.type: Easing.InOutSine }
        NumberAnimation { from: 1.0; to: 0.0; duration: 700; easing.type: Easing.InOutSine }
    }

    visible: showBanner
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        top: true
    }
    margins {
        top: Theme.barHeight + 8
    }

    implicitWidth: bannerCard.implicitWidth
    implicitHeight: bannerCard.implicitHeight
    color: "transparent"

    Rectangle {
        id: bannerCard
        implicitWidth: bannerRow.implicitWidth + 28
        implicitHeight: 38
        radius: 12
        color: "#f5181825"
        border.width: 2
        border.color: Qt.rgba(
            battAlert.accentColor.r,
            battAlert.accentColor.g,
            battAlert.accentColor.b,
            0.45 + 0.55 * battAlert.pulse
        )

        RowLayout {
            id: bannerRow
            anchors.centerIn: parent
            spacing: 10

            Text {
                text: battAlert.isEmergency ? "󰂃" : "󰁺"
                color: battAlert.accentColor
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeIcon + 2
            }

            Text {
                text: "Battery " + battAlert.pct + "% — Plug in charger"
                color: "#cdd6f4"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
                font.bold: true
            }

            Text {
                text: "✕"
                color: "#a6adc8"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSizeSecondary
                leftPadding: 4

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    cursorShape: Qt.PointingHandCursor
                    onClicked: battAlert.bannerDismissed = true
                }
            }
        }
    }
}
