import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: tip

    property var targetScreen: null
    property var bat: null
    property bool isShown: false
    property real anchorCenterX: 1600

    readonly property int cardWidth: 220

    // Live sysfs stats (refreshed on show and every 5s while visible)
    property string batStatus: ""
    property real energyNowWh: -1
    property real energyFullWh: -1
    property real energyDesignWh: -1
    property real powerNowW: -1
    property int cycleCount: -1

    readonly property int pct: (bat && bat.percentage !== undefined) ? Math.round(bat.percentage * 100) : 0
    readonly property bool isCharging: bat !== null && bat.state === UPowerDeviceState.Charging
    readonly property bool isDischarging: bat !== null && (
        bat.state === UPowerDeviceState.Discharging ||
        bat.state === UPowerDeviceState.PendingDischarge
    )
    readonly property bool isFull: bat !== null && bat.state === UPowerDeviceState.FullyCharged

    readonly property real healthPct: (energyFullWh > 0 && energyDesignWh > 0)
        ? Math.min(100, (energyFullWh / energyDesignWh) * 100)
        : -1

    readonly property color healthColor: healthPct < 0 ? "#a6adc8"
        : (healthPct >= 80 ? "#a6e3a1" : (healthPct >= 65 ? "#f9e2af" : "#f38ba8"))

    readonly property color stateColor: isCharging ? "#a6e3a1"
        : (isFull ? "#94e2d5" : (pct <= 20 ? "#f38ba8" : "#89b4fa"))

    readonly property string stateLabel: {
        if (isCharging) return "Charging"
        if (isFull) return "Fully Charged"
        if (isDischarging) return "Discharging"
        if (batStatus.length > 0) return batStatus
        return "Battery"
    }

    readonly property string estimateLabel: isCharging ? "Time to full"
        : (isDischarging ? "Time remaining" : "Estimate")

    readonly property string estimateText: {
        if (isFull) return "Full"

        // Prefer live sysfs calculation, fallback to UPower estimates
        let seconds = -1
        if (isCharging && energyNowWh >= 0 && energyFullWh > energyNowWh && powerNowW > 0.1) {
            seconds = ((energyFullWh - energyNowWh) / powerNowW) * 3600
        } else if (isDischarging && energyNowWh > 0 && powerNowW > 0.1) {
            seconds = (energyNowWh / powerNowW) * 3600
        } else if (bat) {
            if (isCharging && bat.timeToFull > 0) seconds = bat.timeToFull
            else if (isDischarging && bat.timeToEmpty > 0) seconds = bat.timeToEmpty
        }

        if (seconds <= 0 || !isFinite(seconds)) return "Calculating…"
        let totalMin = Math.max(1, Math.round(seconds / 60))
        let h = Math.floor(totalMin / 60)
        let m = totalMin % 60
        if (h > 0 && m > 0) return h + "h " + m + "m"
        if (h > 0) return h + "h"
        return m + "m"
    }

    Process {
        id: statsProc
        command: [
            "sh", "-c",
            "b=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1); [ -z \"$b\" ] && exit 0; " +
            "for f in status energy_now energy_full energy_full_design charge_now charge_full charge_full_design power_now current_now voltage_now cycle_count; do " +
            "[ -r \"$b/$f\" ] && echo \"$f=$(cat \"$b/$f\")\"; done"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                let map = ({})
                let lines = this.text.trim().split("\n")
                for (let i = 0; i < lines.length; i++) {
                    let eq = lines[i].indexOf("=")
                    if (eq === -1) continue
                    map[lines[i].slice(0, eq)] = lines[i].slice(eq + 1).trim()
                }

                tip.batStatus = map.status || ""

                let v = parseFloat(map.voltage_now) || 0
                if (map.energy_now !== undefined) {
                    tip.energyNowWh = (parseFloat(map.energy_now) || 0) / 1e6
                    tip.energyFullWh = (parseFloat(map.energy_full) || 0) / 1e6
                    tip.energyDesignWh = (parseFloat(map.energy_full_design) || 0) / 1e6
                } else if (map.charge_now !== undefined && v > 0) {
                    tip.energyNowWh = ((parseFloat(map.charge_now) || 0) * v) / 1e12
                    tip.energyFullWh = ((parseFloat(map.charge_full) || 0) * v) / 1e12
                    tip.energyDesignWh = ((parseFloat(map.charge_full_design) || 0) * v) / 1e12
                }

                if (map.power_now !== undefined) {
                    tip.powerNowW = (parseFloat(map.power_now) || 0) / 1e6
                } else if (map.current_now !== undefined && v > 0) {
                    tip.powerNowW = ((parseFloat(map.current_now) || 0) * v) / 1e12
                } else {
                    tip.powerNowW = -1
                }

                let cc = parseInt(map.cycle_count)
                tip.cycleCount = isNaN(cc) ? -1 : cc
            }
        }
    }

    onIsShownChanged: {
        if (isShown && !statsProc.running) {
            statsProc.running = true
        }
    }

    Timer {
        interval: 5000
        running: tip.isShown
        repeat: true
        onTriggered: {
            if (!statsProc.running) statsProc.running = true
        }
    }

    screen: targetScreen
    visible: isShown && bat !== null && bat.ready && targetScreen !== null
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}
    color: "transparent"

    anchors {
        top: true
        left: true
    }

    margins {
        top: Theme.barHeight + 4
        left: {
            let sw = targetScreen ? targetScreen.width : 1920
            let desired = Math.round(anchorCenterX - cardWidth / 2)
            return Math.max(8, Math.min(desired, sw - cardWidth - 8))
        }
    }

    implicitWidth: cardWidth
    implicitHeight: card.implicitHeight

    Rectangle {
        id: card
        width: tip.cardWidth
        implicitHeight: col.implicitHeight + 24
        radius: 14
        color: "#ee181825"
        border.width: 1
        border.color: "#313244"

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            // Header: state + percentage
            RowLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    text: tip.stateLabel
                    color: tip.stateColor
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    font.bold: true
                    Layout.fillWidth: true
                }

                Text {
                    text: tip.pct + "%"
                    color: "#cdd6f4"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize
                    font.bold: true
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 1
                color: "#313244"
            }

            // Time estimate row
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: tip.estimateLabel
                    color: "#a6adc8"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSecondary
                    Layout.fillWidth: true
                }
                Text {
                    text: tip.estimateText
                    color: "#cdd6f4"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSecondary
                    font.bold: true
                }
            }

            // Power draw row
            RowLayout {
                visible: tip.powerNowW > 0.05
                Layout.fillWidth: true
                Text {
                    text: tip.isCharging ? "Charge rate" : "Power draw"
                    color: "#a6adc8"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSecondary
                    Layout.fillWidth: true
                }
                Text {
                    text: tip.powerNowW.toFixed(1) + " W"
                    color: "#cdd6f4"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSizeSecondary
                }
            }

            // Health section
            ColumnLayout {
                visible: tip.healthPct >= 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "Battery health"
                        color: "#a6adc8"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSecondary
                        Layout.fillWidth: true
                    }
                    Text {
                        text: tip.healthPct.toFixed(0) + "%"
                        color: tip.healthColor
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSecondary
                        font.bold: true
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 5
                    radius: 3
                    color: "#313244"

                    Rectangle {
                        width: Math.max(0, Math.min(1, tip.healthPct / 100)) * parent.width
                        height: parent.height
                        radius: 3
                        color: tip.healthColor
                    }
                }

                RowLayout {
                    visible: tip.energyFullWh > 0 && tip.energyDesignWh > 0
                    Layout.fillWidth: true
                    Text {
                        text: tip.energyFullWh.toFixed(1) + " / " + tip.energyDesignWh.toFixed(1) + " Wh"
                        color: "#6c7086"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        Layout.fillWidth: true
                    }
                    Text {
                        visible: tip.cycleCount > 0
                        text: tip.cycleCount + " cycles"
                        color: "#6c7086"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSizeSmall
                    }
                }
            }
        }
    }
}
