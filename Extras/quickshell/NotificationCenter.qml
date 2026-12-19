import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: nc

    property var service: null
    property bool isOpen: false
    property real anchorX: 0
    property double nowMs: Date.now()

    signal closeRequested()

    visible: isOpen
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    onIsOpenChanged: {
        if (isOpen) {
            nc.nowMs = Date.now()
            if (nc.service) {
                nc.service.markAllRead()
            }
        }
    }

    Timer {
        interval: 30000
        repeat: true
        running: nc.isOpen
        onTriggered: nc.nowMs = Date.now()
    }

    function resolveIconSource(iconOrImage) {
        if (!iconOrImage || iconOrImage.length === 0) return ""
        if (iconOrImage.startsWith("/") || iconOrImage.startsWith("file://") || iconOrImage.startsWith("image://")) {
            return iconOrImage.startsWith("/") ? ("file://" + iconOrImage) : iconOrImage
        }
        let path = Quickshell.iconPath(iconOrImage, true)
        return path || ""
    }

    function urgencyColor(urgency) {
        if (urgency === NotificationUrgency.Critical) return "#f38ba8"
        if (urgency === NotificationUrgency.Low) return "#6c7086"
        return "#89b4fa"
    }

    function formatRelativeTime(timestampMs, refNowMs) {
        let diffSec = Math.max(0, Math.floor((refNowMs - timestampMs) / 1000))
        if (diffSec < 60) return "just now"
        let diffMin = Math.floor(diffSec / 60)
        if (diffMin < 60) return diffMin + "m ago"
        let diffHr = Math.floor(diffMin / 60)
        if (diffHr < 24) return diffHr + "h ago"
        let d = new Date(timestampMs)
        return Qt.formatDateTime(d, "MMM d, hh:mm AP")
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
        onClicked: nc.closeRequested()
    }

    readonly property var items: (nc.service && nc.service.history) ? nc.service.history : []
    readonly property bool isDnd: nc.service ? nc.service.dnd : false

    // Visible Notification Center Card
    Rectangle {
        id: panelCard
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 40
        anchors.rightMargin: 8

        width: 360
        height: Math.min(540, headerCol.implicitHeight + 28 + (nc.items.length === 0 ? 110 : Math.min(430, Math.max(110, listView.contentHeight + 4))))
        radius: 12
        color: "#f5181825"
        border.color: "#313244"
        border.width: 1

        // Absorb clicks inside the card
        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: rootCol
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // Header
            ColumnLayout {
                id: headerCol
                Layout.fillWidth: true
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: "Notifications"
                        color: "#cdd6f4"
                        font.pixelSize: Theme.fontSizeTitle + 1
                        font.bold: true
                        Layout.fillWidth: true
                    }

                    Rectangle {
                        visible: nc.items.length > 0
                        radius: 8
                        color: "#313244"
                        implicitWidth: countText.implicitWidth + 10
                        implicitHeight: 18

                        Text {
                            id: countText
                            anchors.centerIn: parent
                            text: String(nc.items.length)
                            color: "#a6adc8"
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                        }
                    }

                    // DND toggle button
                    Rectangle {
                        implicitWidth: dndRow.implicitWidth + 14
                        implicitHeight: 24
                        radius: 6
                        color: nc.isDnd ? "#f38ba8" : (dndArea.containsMouse ? "#313244" : "#252536")
                        border.color: nc.isDnd ? "#f38ba8" : "#313244"
                        border.width: 1

                        RowLayout {
                            id: dndRow
                            anchors.centerIn: parent
                            spacing: 4

                            Text {
                                text: nc.isDnd ? "󰂛" : "󰂚"
                                color: nc.isDnd ? "#181825" : "#cdd6f4"
                                font.pixelSize: Theme.fontSize
                            }

                            Text {
                                text: nc.isDnd ? "DND On" : "DND"
                                color: nc.isDnd ? "#181825" : "#a6adc8"
                                font.pixelSize: Theme.fontSizeSecondary
                                font.bold: nc.isDnd
                            }
                        }

                        MouseArea {
                            id: dndArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (nc.service) nc.service.toggleDnd()
                            }
                        }
                    }

                    // Clear All button
                    Rectangle {
                        implicitWidth: clearLabel.implicitWidth + 14
                        implicitHeight: 24
                        radius: 6
                        color: (nc.items.length > 0 && clearArea.containsMouse) ? "#313244" : "#252536"
                        border.color: "#313244"
                        border.width: 1
                        opacity: nc.items.length > 0 ? 1.0 : 0.45

                        Text {
                            id: clearLabel
                            anchors.centerIn: parent
                            text: "Clear All"
                            color: (nc.items.length > 0 && clearArea.containsMouse) ? "#f38ba8" : "#a6adc8"
                            font.pixelSize: Theme.fontSizeSecondary
                        }

                        MouseArea {
                            id: clearArea
                            anchors.fill: parent
                            enabled: nc.items.length > 0
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (nc.service) nc.service.clearHistory()
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: "#313244"
                }
            }

            // Empty state
            Item {
                visible: nc.items.length === 0
                Layout.fillWidth: true
                Layout.fillHeight: true

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 6

                    Text {
                        text: nc.isDnd ? "󰂛" : "󰂚"
                        color: "#45475a"
                        font.pixelSize: Theme.fontSizeDisplay
                        horizontalAlignment: Text.AlignHCenter
                        Layout.fillWidth: true
                    }

                    Text {
                        text: nc.isDnd ? "Do Not Disturb is on" : "No notifications"
                        color: "#6c7086"
                        font.pixelSize: Theme.fontSize
                        horizontalAlignment: Text.AlignHCenter
                        Layout.fillWidth: true
                    }
                }
            }

            // Scrollable history list
            ListView {
                id: listView
                visible: nc.items.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                model: nc.items
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    id: histCard
                    required property var modelData

                    readonly property bool isCritical: modelData.urgency === NotificationUrgency.Critical
                    readonly property string iconSource: nc.resolveIconSource(
                        modelData.image && modelData.image.length > 0 ? modelData.image : modelData.appIcon
                    )
                    readonly property var visibleActions: {
                        if (!modelData.canAct || !modelData.actions) return []
                        return modelData.actions.filter(a => a.identifier !== "default" && a.text && a.text.length > 0)
                    }

                    width: listView.width
                    implicitHeight: histInner.implicitHeight + 18
                    radius: 10
                    color: "#1e1e2e"
                    border.color: isCritical ? "#f38ba8" : "#313244"
                    border.width: 1
                    clip: true

                    // Left urgency accent bar
                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: 3
                        color: nc.urgencyColor(histCard.modelData.urgency)
                    }

                    ColumnLayout {
                        id: histInner
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        anchors.topMargin: 9
                        spacing: 5

                        // Top row: icon, app name, timestamp, remove button
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Image {
                                visible: histCard.iconSource.length > 0
                                source: histCard.iconSource
                                Layout.preferredWidth: 14
                                Layout.preferredHeight: 14
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                            }

                            Text {
                                text: histCard.modelData.appName || "Notification"
                                color: "#a6adc8"
                                font.pixelSize: Theme.fontSizeSmall
                                font.bold: true
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }

                            Text {
                                text: nc.formatRelativeTime(histCard.modelData.timestamp, nc.nowMs)
                                color: "#6c7086"
                                font.pixelSize: Theme.fontSizeSmall
                            }

                            Rectangle {
                                implicitWidth: 18
                                implicitHeight: 18
                                radius: 4
                                color: removeArea.containsMouse ? "#313244" : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "×"
                                    color: removeArea.containsMouse ? "#f38ba8" : "#6c7086"
                                    font.pixelSize: Theme.fontSize
                                    font.bold: true
                                }

                                MouseArea {
                                    id: removeArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (nc.service) {
                                            nc.service.removeHistoryItem(histCard.modelData.id)
                                        }
                                    }
                                }
                            }
                        }

                        // Summary
                        Text {
                            visible: text.length > 0
                            text: histCard.modelData.summary
                            color: "#cdd6f4"
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                        }

                        // Body
                        Text {
                            visible: text.length > 0
                            text: histCard.modelData.body
                            textFormat: Text.AutoText
                            color: "#bac2de"
                            font.pixelSize: Theme.fontSizeSecondary
                            wrapMode: Text.Wrap
                            Layout.fillWidth: true
                        }

                        // Action buttons (when notification is still live/tracked)
                        Flow {
                            visible: histCard.visibleActions.length > 0
                            Layout.fillWidth: true
                            Layout.topMargin: 2
                            spacing: 6

                            Repeater {
                                model: histCard.visibleActions

                                delegate: Rectangle {
                                    id: histActBtn
                                    required property var modelData

                                    implicitWidth: histActLabel.implicitWidth + 14
                                    implicitHeight: 22
                                    radius: 6
                                    color: histActArea.containsMouse ? "#45475a" : "#252536"
                                    border.color: histActArea.containsMouse ? "#89b4fa" : "#313244"
                                    border.width: 1

                                    Text {
                                        id: histActLabel
                                        anchors.centerIn: parent
                                        text: histActBtn.modelData.text
                                        color: "#cdd6f4"
                                        font.pixelSize: Theme.fontSizeSmall
                                    }

                                    MouseArea {
                                        id: histActArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (nc.service) {
                                                nc.service.invokeAction(histCard.modelData.id, histActBtn.modelData.identifier)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
