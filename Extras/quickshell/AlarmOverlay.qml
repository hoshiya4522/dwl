import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: overlay

    property var timerService: null
    signal openRequested()

    readonly property bool ringing: timerService !== null && Boolean(timerService.alarmRinging)
    readonly property string alarmSource: timerService ? String(timerService.alarmSource || "") : ""
    readonly property bool isPomo: alarmSource === "pomo"
    readonly property bool isTimer: alarmSource === "timer"
    readonly property bool isAlarm: alarmSource === "alarm"
    readonly property string sourceLabel: isPomo ? "Pomodoro" : (isTimer ? "Timer" : "Alarm")
    readonly property color accentColor: isPomo ? "#f38ba8" : (isAlarm ? "#f9e2af" : "#fab387")
    readonly property int snoozeCount: timerService ? Number(timerService.alarmSnoozeCount || 0) : 0
    readonly property string titleText: {
        if (timerService && timerService.alarmTitle && String(timerService.alarmTitle).length > 0) {
            return String(timerService.alarmTitle)
        }
        return sourceLabel + " finished"
    }
    readonly property string bodyText: timerService ? String(timerService.alarmBody || "") : ""

    property real pulse: 0.0

    SequentialAnimation on pulse {
        running: overlay.ringing
        loops: Animation.Infinite
        NumberAnimation {
            from: 0.0
            to: 1.0
            duration: 650
            easing.type: Easing.InOutSine
        }
        NumberAnimation {
            from: 1.0
            to: 0.0
            duration: 650
            easing.type: Easing.InOutSine
        }
    }

    visible: ringing
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        top: true
    }
    margins {
        top: Theme.barHeight + 10
    }

    implicitWidth: 380
    implicitHeight: card.implicitHeight
    color: "transparent"

    Rectangle {
        id: card
        width: overlay.implicitWidth
        implicitHeight: contentCol.implicitHeight + 28
        radius: 14
        color: "#f5181825"
        border.width: 2
        border.color: Qt.rgba(
            overlay.accentColor.r,
            overlay.accentColor.g,
            overlay.accentColor.b,
            0.45 + 0.55 * overlay.pulse
        )

        // Subtle outer glow wash inside the card top edge
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 2
            height: 44
            radius: 12
            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: Qt.rgba(
                        overlay.accentColor.r,
                        overlay.accentColor.g,
                        overlay.accentColor.b,
                        0.14 + 0.10 * overlay.pulse
                    )
                }
                GradientStop {
                    position: 1.0
                    color: "transparent"
                }
            }
        }

        ColumnLayout {
            id: contentCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 12

            // Header: pulsing icon, source badge, snooze count, Open button
            Item {
                Layout.fillWidth: true
                implicitHeight: headerRow.implicitHeight

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: overlay.openRequested()
                }

                RowLayout {
                    id: headerRow
                    anchors.fill: parent
                    spacing: 8

                    Rectangle {
                        implicitWidth: 28
                        implicitHeight: 28
                        radius: 8
                        color: Qt.rgba(
                            overlay.accentColor.r,
                            overlay.accentColor.g,
                            overlay.accentColor.b,
                            0.18 + 0.16 * overlay.pulse
                        )
                        border.width: 1
                        border.color: Qt.rgba(
                            overlay.accentColor.r,
                            overlay.accentColor.g,
                            overlay.accentColor.b,
                            0.4 + 0.4 * overlay.pulse
                        )

                        Text {
                            anchors.centerIn: parent
                            text: "󰀠"
                            color: overlay.accentColor
                            font.pixelSize: Theme.fontSizeIcon + 1
                            scale: 0.92 + 0.14 * overlay.pulse
                        }
                    }

                    Rectangle {
                        implicitWidth: sourceBadgeText.implicitWidth + 12
                        implicitHeight: 20
                        radius: 6
                        color: Qt.rgba(
                            overlay.accentColor.r,
                            overlay.accentColor.g,
                            overlay.accentColor.b,
                            0.20
                        )

                        Text {
                            id: sourceBadgeText
                            anchors.centerIn: parent
                            text: overlay.sourceLabel.toUpperCase()
                            color: overlay.accentColor
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                        }
                    }

                    Rectangle {
                        visible: overlay.snoozeCount > 0
                        implicitWidth: snoozeBadgeText.implicitWidth + 10
                        implicitHeight: 20
                        radius: 6
                        color: "#313244"

                        Text {
                            id: snoozeBadgeText
                            anchors.centerIn: parent
                            text: "SNOOZED ×" + overlay.snoozeCount
                            color: "#f9e2af"
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        implicitWidth: openLabel.implicitWidth + 14
                        implicitHeight: 22
                        radius: 6
                        color: openArea.containsMouse ? "#45475a" : "#252536"
                        border.color: openArea.containsMouse ? "#89b4fa" : "#313244"
                        border.width: 1

                        Text {
                            id: openLabel
                            anchors.centerIn: parent
                            text: "Open"
                            color: "#cdd6f4"
                            font.pixelSize: Theme.fontSizeSecondary
                        }

                        MouseArea {
                            id: openArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: overlay.openRequested()
                        }
                    }
                }
            }

            // Title + Body
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                Text {
                    text: overlay.titleText
                    color: "#cdd6f4"
                    font.pixelSize: Theme.fontSize + 2
                    font.bold: true
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }

                Text {
                    visible: overlay.bodyText.length > 0
                    text: overlay.bodyText
                    color: "#bac2de"
                    font.pixelSize: Theme.fontSizeSecondary + 1
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
            }

            // Action Buttons
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    id: snooze1Btn
                    Layout.fillWidth: true
                    implicitHeight: 30
                    radius: 8
                    color: snooze1Area.containsMouse ? "#45475a" : "#252536"
                    border.color: snooze1Area.containsMouse ? "#585b70" : "#313244"
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "+1m"
                        color: "#cdd6f4"
                        font.pixelSize: Theme.fontSizeSecondary + 1
                        font.bold: true
                    }

                    MouseArea {
                        id: snooze1Area
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (overlay.timerService) overlay.timerService.snoozeAlarm(1)
                        }
                    }
                }

                Rectangle {
                    id: snooze5Btn
                    Layout.fillWidth: true
                    implicitHeight: 30
                    radius: 8
                    color: snooze5Area.containsMouse
                        ? Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.30)
                        : Qt.rgba(overlay.accentColor.r, overlay.accentColor.g, overlay.accentColor.b, 0.18)
                    border.color: overlay.accentColor
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "Snooze +5m"
                        color: "#cdd6f4"
                        font.pixelSize: Theme.fontSizeSecondary + 1
                        font.bold: true
                    }

                    MouseArea {
                        id: snooze5Area
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (overlay.timerService) overlay.timerService.snoozeAlarm(5)
                        }
                    }
                }

                Rectangle {
                    id: snooze10Btn
                    Layout.fillWidth: true
                    implicitHeight: 30
                    radius: 8
                    color: snooze10Area.containsMouse ? "#45475a" : "#252536"
                    border.color: snooze10Area.containsMouse ? "#585b70" : "#313244"
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "+10m"
                        color: "#cdd6f4"
                        font.pixelSize: Theme.fontSizeSecondary + 1
                        font.bold: true
                    }

                    MouseArea {
                        id: snooze10Area
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (overlay.timerService) overlay.timerService.snoozeAlarm(10)
                        }
                    }
                }

                Rectangle {
                    id: dismissBtn
                    Layout.fillWidth: true
                    implicitHeight: 30
                    radius: 8
                    color: dismissArea.containsMouse ? Qt.lighter(overlay.accentColor, 1.1) : overlay.accentColor

                    Text {
                        anchors.centerIn: parent
                        text: "Dismiss"
                        color: "#11111b"
                        font.pixelSize: Theme.fontSizeSecondary + 1
                        font.bold: true
                    }

                    MouseArea {
                        id: dismissArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (overlay.timerService) overlay.timerService.dismissAlarm()
                        }
                    }
                }
            }
        }
    }
}
