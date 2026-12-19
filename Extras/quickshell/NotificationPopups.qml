import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: popupWindow

    property var service: null

    visible: service !== null && service.activePopups && service.activePopups.length > 0
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        top: true
        right: true
    }
    margins {
        top: 42
        right: 10
    }

    implicitWidth: 360
    implicitHeight: popupCol.implicitHeight
    color: "transparent"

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

    ColumnLayout {
        id: popupCol
        width: parent.width
        spacing: 8

        Repeater {
            model: popupWindow.service ? popupWindow.service.activePopups : []

            delegate: Rectangle {
                id: card
                required property var modelData

                readonly property bool isCritical: modelData.urgency === NotificationUrgency.Critical
                readonly property string iconSource: popupWindow.resolveIconSource(
                    modelData.image && modelData.image.length > 0 ? modelData.image : modelData.appIcon
                )
                readonly property bool hasDefaultAction: {
                    if (!modelData.canAct || !modelData.actions) return false
                    for (let i = 0; i < modelData.actions.length; i++) {
                        if (modelData.actions[i].identifier === "default") return true
                    }
                    return false
                }
                readonly property var visibleActions: {
                    if (!modelData.canAct || !modelData.actions) return []
                    return modelData.actions.filter(a => a.identifier !== "default" && a.text && a.text.length > 0)
                }

                Layout.fillWidth: true
                implicitHeight: cardInner.implicitHeight + 20
                radius: 12
                color: "#f5181825"
                border.color: isCritical ? "#f38ba8" : "#313244"
                border.width: isCritical ? 1.5 : 1
                clip: true

                // Urgency accent strip on left edge
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: 3
                    color: popupWindow.urgencyColor(card.modelData.urgency)
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!popupWindow.service) return
                        if (card.hasDefaultAction) {
                            popupWindow.service.invokeAction(card.modelData.id, "default")
                        } else {
                            popupWindow.service.dismissPopup(card.modelData.id)
                        }
                    }
                }

                ColumnLayout {
                    id: cardInner
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 14
                    anchors.rightMargin: 12
                    anchors.topMargin: 10
                    spacing: 6

                    // Top row: icon, app name, urgency tag, close button
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Image {
                            visible: card.iconSource.length > 0
                            source: card.iconSource
                            Layout.preferredWidth: 16
                            Layout.preferredHeight: 16
                            fillMode: Image.PreserveAspectFit
                            smooth: true
                        }

                        Text {
                            text: card.modelData.appName || "Notification"
                            color: "#a6adc8"
                            font.pixelSize: 11
                            font.bold: true
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            visible: card.isCritical
                            radius: 4
                            color: "#33f38ba8"
                            implicitWidth: critText.implicitWidth + 8
                            implicitHeight: 16

                            Text {
                                id: critText
                                anchors.centerIn: parent
                                text: "CRITICAL"
                                color: "#f38ba8"
                                font.pixelSize: 9
                                font.bold: true
                            }
                        }

                        Rectangle {
                            implicitWidth: 20
                            implicitHeight: 20
                            radius: 5
                            color: closeArea.containsMouse ? "#313244" : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: "×"
                                color: closeArea.containsMouse ? "#f38ba8" : "#6c7086"
                                font.pixelSize: 14
                                font.bold: true
                            }

                            MouseArea {
                                id: closeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (popupWindow.service) {
                                        popupWindow.service.dismissPopup(card.modelData.id)
                                    }
                                }
                            }
                        }
                    }

                    // Summary
                    Text {
                        visible: text.length > 0
                        text: card.modelData.summary
                        color: "#cdd6f4"
                        font.pixelSize: 13
                        font.bold: true
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    // Body
                    Text {
                        visible: text.length > 0
                        text: card.modelData.body
                        textFormat: Text.AutoText
                        color: "#bac2de"
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                        maximumLineCount: 4
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    // Action buttons
                    Flow {
                        visible: card.visibleActions.length > 0
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        spacing: 6

                        Repeater {
                            model: card.visibleActions

                            delegate: Rectangle {
                                id: actionBtn
                                required property var modelData

                                implicitWidth: actionLabel.implicitWidth + 16
                                implicitHeight: 24
                                radius: 6
                                color: actionArea.containsMouse ? "#45475a" : "#252536"
                                border.color: actionArea.containsMouse ? "#89b4fa" : "#313244"
                                border.width: 1

                                Text {
                                    id: actionLabel
                                    anchors.centerIn: parent
                                    text: actionBtn.modelData.text
                                    color: "#cdd6f4"
                                    font.pixelSize: 11
                                }

                                MouseArea {
                                    id: actionArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (popupWindow.service) {
                                            popupWindow.service.invokeAction(card.modelData.id, actionBtn.modelData.identifier)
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
