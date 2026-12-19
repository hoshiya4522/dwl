import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: popupWindow

    property var service: null
    readonly property int cardWidth: 360
    readonly property int rightGap: 10
    readonly property int slideDistance: cardWidth + rightGap

    visible: popupModel.count > 0
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        top: true
        right: true
    }
    margins {
        top: 42
        right: 0
    }

    implicitWidth: cardWidth + rightGap
    implicitHeight: popupCol.implicitHeight
    color: "transparent"

    ListModel {
        id: popupModel
    }

    Connections {
        target: popupWindow.service
        function onActivePopupsChanged() {
            popupWindow.syncPopups()
        }
    }

    onServiceChanged: popupWindow.syncPopups()
    Component.onCompleted: popupWindow.syncPopups()

    function _toModelEntry(item) {
        return {
            notifId: Number(item.id),
            appName: String(item.appName || ""),
            appIcon: String(item.appIcon || ""),
            summary: String(item.summary || ""),
            body: String(item.body || ""),
            image: String(item.image || ""),
            urgency: Number(item.urgency !== undefined ? item.urgency : NotificationUrgency.Normal),
            timestamp: Number(item.timestamp || 0),
            timeoutMs: Number(item.timeoutMs || 0),
            expiresAt: Number(item.expiresAt || 0),
            isPersistent: item.isPersistent !== undefined ? Boolean(item.isPersistent) : (Number(item.timeoutMs || 0) <= 0),
            canAct: Boolean(item.canAct),
            actionsJson: JSON.stringify(item.actions || []),
            closing: false
        }
    }

    function syncPopups() {
        if (!popupWindow.service) {
            popupModel.clear()
            return
        }

        let incoming = popupWindow.service.activePopups || []
        let incomingById = ({})
        for (let i = 0; i < incoming.length; i++) {
            incomingById[String(incoming[i].id)] = incoming[i]
        }

        let existingIds = ({})
        for (let i = 0; i < popupModel.count; i++) {
            let entry = popupModel.get(i)
            let key = String(entry.notifId)
            existingIds[key] = true

            if (incomingById[key] === undefined) {
                if (!entry.closing) {
                    popupModel.setProperty(i, "closing", true)
                }
            } else {
                let updated = incomingById[key]
                let nextActionsJson = JSON.stringify(updated.actions || [])
                if (entry.closing) {
                    popupModel.setProperty(i, "closing", false)
                }
                if (entry.appName !== String(updated.appName || "")) {
                    popupModel.setProperty(i, "appName", String(updated.appName || ""))
                }
                if (entry.appIcon !== String(updated.appIcon || "")) {
                    popupModel.setProperty(i, "appIcon", String(updated.appIcon || ""))
                }
                if (entry.summary !== String(updated.summary || "")) {
                    popupModel.setProperty(i, "summary", String(updated.summary || ""))
                }
                if (entry.body !== String(updated.body || "")) {
                    popupModel.setProperty(i, "body", String(updated.body || ""))
                }
                if (entry.image !== String(updated.image || "")) {
                    popupModel.setProperty(i, "image", String(updated.image || ""))
                }
                let nextUrgency = Number(updated.urgency !== undefined ? updated.urgency : NotificationUrgency.Normal)
                if (entry.urgency !== nextUrgency) {
                    popupModel.setProperty(i, "urgency", nextUrgency)
                }
                if (entry.timeoutMs !== Number(updated.timeoutMs || 0)) {
                    popupModel.setProperty(i, "timeoutMs", Number(updated.timeoutMs || 0))
                }
                if (entry.expiresAt !== Number(updated.expiresAt || 0)) {
                    popupModel.setProperty(i, "expiresAt", Number(updated.expiresAt || 0))
                }
                if (entry.timestamp !== Number(updated.timestamp || 0)) {
                    popupModel.setProperty(i, "timestamp", Number(updated.timestamp || 0))
                }
                let nextPersistent = updated.isPersistent !== undefined ? Boolean(updated.isPersistent) : (Number(updated.timeoutMs || 0) <= 0)
                if (entry.isPersistent !== nextPersistent) {
                    popupModel.setProperty(i, "isPersistent", nextPersistent)
                }
                if (entry.canAct !== Boolean(updated.canAct)) {
                    popupModel.setProperty(i, "canAct", Boolean(updated.canAct))
                }
                if (entry.actionsJson !== nextActionsJson) {
                    popupModel.setProperty(i, "actionsJson", nextActionsJson)
                }
            }
        }

        // Insert new popups from oldest to newest so index 0 matches activePopups[0]
        for (let i = incoming.length - 1; i >= 0; i--) {
            let item = incoming[i]
            let key = String(item.id)
            if (!existingIds[key]) {
                popupModel.insert(0, popupWindow._toModelEntry(item))
            }
        }
    }

    function _finalizeRemove(id) {
        let key = String(id)
        for (let i = 0; i < popupModel.count; i++) {
            let entry = popupModel.get(i)
            if (String(entry.notifId) === key && entry.closing) {
                popupModel.remove(i)
                return
            }
        }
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

    Column {
        id: popupCol
        x: 0
        width: popupWindow.cardWidth
        spacing: 8

        move: Transition {
            NumberAnimation {
                properties: "y"
                duration: 200
                easing.type: Easing.OutCubic
            }
        }

        Repeater {
            model: popupModel

            delegate: Rectangle {
                id: card
                required property int notifId
                required property string appName
                required property string appIcon
                required property string summary
                required property string body
                required property string image
                required property int urgency
                required property double timestamp
                required property double timeoutMs
                required property double expiresAt
                required property bool isPersistent
                required property bool canAct
                required property string actionsJson
                required property bool closing

                property real slideOffset: popupWindow.slideDistance
                property real progress: 1.0
                readonly property bool hasTimeout: !card.isPersistent && card.timeoutMs > 0 && card.expiresAt > 0
                readonly property bool isCritical: card.urgency === NotificationUrgency.Critical
                readonly property string iconSource: popupWindow.resolveIconSource(
                    card.image && card.image.length > 0 ? card.image : card.appIcon
                )
                readonly property var parsedActions: {
                    try {
                        let arr = JSON.parse(card.actionsJson || "[]")
                        return Array.isArray(arr) ? arr : []
                    } catch (e) {
                        return []
                    }
                }
                readonly property bool hasDefaultAction: {
                    if (!card.canAct) return false
                    for (let i = 0; i < card.parsedActions.length; i++) {
                        if (card.parsedActions[i].identifier === "default") return true
                    }
                    return false
                }
                readonly property var visibleActions: {
                    if (!card.canAct) return []
                    return card.parsedActions.filter(a => a.identifier !== "default" && a.text && a.text.length > 0)
                }

                width: popupWindow.cardWidth
                implicitHeight: cardInner.implicitHeight + 20
                radius: 12
                color: "#f5181825"
                border.color: isCritical ? "#f38ba8" : "#313244"
                border.width: isCritical ? 1.5 : 1
                opacity: 0.0

                transform: Translate {
                    x: card.slideOffset
                }

                function _restartProgress() {
                    progressAnim.stop()
                    if (card.hasTimeout) {
                        let remaining = Math.max(0, card.expiresAt - Date.now())
                        card.progress = Math.max(0, Math.min(1, remaining / card.timeoutMs))
                        if (remaining > 0) {
                            progressAnim.from = card.progress
                            progressAnim.to = 0.0
                            progressAnim.duration = remaining
                            progressAnim.start()
                        }
                    } else {
                        card.progress = 1.0
                    }
                }

                NumberAnimation {
                    id: progressAnim
                    target: card
                    property: "progress"
                    easing.type: Easing.Linear
                }

                ParallelAnimation {
                    id: enterAnim
                    NumberAnimation {
                        target: card
                        property: "slideOffset"
                        to: 0
                        duration: 280
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: card
                        property: "opacity"
                        to: 1.0
                        duration: 180
                        easing.type: Easing.OutCubic
                    }
                }

                ParallelAnimation {
                    id: exitAnim
                    NumberAnimation {
                        target: card
                        property: "slideOffset"
                        to: popupWindow.slideDistance
                        duration: 220
                        easing.type: Easing.InCubic
                    }
                    NumberAnimation {
                        target: card
                        property: "opacity"
                        to: 0.0
                        duration: 180
                        easing.type: Easing.InCubic
                    }
                    onFinished: {
                        if (card.closing) {
                            popupWindow._finalizeRemove(card.notifId)
                        }
                    }
                }

                onClosingChanged: {
                    if (card.closing) {
                        enterAnim.stop()
                        progressAnim.stop()
                        exitAnim.start()
                    } else {
                        exitAnim.stop()
                        enterAnim.start()
                        card._restartProgress()
                    }
                }

                onExpiresAtChanged: {
                    if (!card.closing) card._restartProgress()
                }

                onTimeoutMsChanged: {
                    if (!card.closing) card._restartProgress()
                }

                Component.onCompleted: {
                    if (card.closing) {
                        exitAnim.start()
                    } else {
                        enterAnim.start()
                        card._restartProgress()
                    }
                }

                // Vertical time progress bar cleanly inset inside the rounded card bounds
                Item {
                    id: progressTrack
                    anchors.left: parent.left
                    anchors.leftMargin: 6
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.topMargin: 10
                    anchors.bottomMargin: 10
                    width: 4

                    // Subtle background track for timed notifications
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: "#22cdd6f4"
                        visible: card.hasTimeout
                    }

                    // Shrinking fill anchored to the bottom-left
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: Math.max(0, parent.height * card.progress)
                        radius: width / 2
                        color: popupWindow.urgencyColor(card.urgency)
                        visible: height > 0.5
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (!popupWindow.service) return
                        if (card.hasDefaultAction) {
                            popupWindow.service.invokeAction(card.notifId, "default")
                        } else {
                            popupWindow.service.dismissPopup(card.notifId)
                        }
                    }
                }

                ColumnLayout {
                    id: cardInner
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 18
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
                            text: card.appName || "Notification"
                            color: "#a6adc8"
                            font.pixelSize: Theme.fontSizeSecondary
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
                                font.pixelSize: Theme.fontSizeSmall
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
                                font.pixelSize: Theme.fontSizeTitle
                                font.bold: true
                            }

                            MouseArea {
                                id: closeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (popupWindow.service) {
                                        popupWindow.service.dismissPopup(card.notifId)
                                    }
                                }
                            }
                        }
                    }

                    // Summary
                    Text {
                        visible: text.length > 0
                        text: card.summary
                        color: "#cdd6f4"
                        font.pixelSize: Theme.fontSize
                        font.bold: true
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }

                    // Body
                    Text {
                        visible: text.length > 0
                        text: card.body
                        textFormat: Text.AutoText
                        color: "#bac2de"
                        font.pixelSize: Theme.fontSizeSecondary + 1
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
                                    font.pixelSize: Theme.fontSizeSecondary
                                }

                                MouseArea {
                                    id: actionArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (popupWindow.service) {
                                            popupWindow.service.invokeAction(card.notifId, actionBtn.modelData.identifier)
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
