import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

ShellRoot {
    id: root

    property bool panelOpen: false
    property bool calendarOpen: false
    property bool notificationsOpen: false
    property var monitors: ({})
    property var clipboardHistory: []
    readonly property bool deduplicateTagIcons: true

    property var wifiDevice: {
        let devs = Networking.devices.values
        for (let i = 0; i < devs.length; i++) {
            if (devs[i] && devs[i].type === DeviceType.Wifi) return devs[i]
        }
        return null
    }

    PwObjectTracker {
        objects: [Pipewire.defaultAudioSink]
    }

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
    }

    // --- DWL click actions (requires dwl IPC patch + dwlmsg) ---
    function switchTag(tagIndex) {
        Quickshell.execDetached(["dwlmsg", "-s", "-t", String(tagIndex)])
    }

    function cycleLayout(currentSym) {
        // Cycles: []= (0) -> ><> (1) -> [M] (2) -> []= (0)
        let nextIdx = 0
        if (currentSym === "[]=") nextIdx = 1
        else if (currentSym === "><>") nextIdx = 2
        else nextIdx = 0
        Quickshell.execDetached(["dwlmsg", "-s", "-l", String(nextIdx)])
    }

    // --- Icon helpers (Nerd Font) ---
    function layoutIcon(sym) {
        if (sym === "[]=") return "󰙀" // Tiled
        if (sym === "><>") return "󰖲" // Floating
        if (sym === "[M]") return "󰊓" // Monocle
        return sym
    }

    function volIcon(sink) {
        if (!sink || !sink.audio || sink.audio.muted) return "󰝟"
        let v = sink.audio.volume
        if (v < 0.01) return "󰝟"
        if (v < 0.35) return "󰕿"
        if (v < 0.70) return "󰖀"
        return "󰕾"
    }

    function batIcon(bat) {
        if (!bat) return "󰂑"
        if (bat.state === UPowerDeviceState.Charging) return "󰂄"
        let p = Math.round(bat.percentage * 100)
        if (p >= 95) return "󰁹"
        if (p >= 80) return "󰂁"
        if (p >= 60) return "󰁿"
        if (p >= 40) return "󰁽"
        if (p >= 20) return "󰁻"
        return "󰂃"
    }

    function resolveAppIcon(appId) {
        if (!appId) return ""
        let id = appId.trim()
        if (!id) return ""

        let entry = DesktopEntries.byId(id)
        if (!entry) entry = DesktopEntries.heuristicLookup(id)
        if (entry && entry.icon) {
            let path = Quickshell.iconPath(entry.icon, true)
            if (path && path.length > 0) return path
        }

        let direct = Quickshell.iconPath(id, true)
        if (direct && direct.length > 0) return direct

        let lower = id.toLowerCase()
        if (lower !== id) {
            let lowerPath = Quickshell.iconPath(lower, true)
            if (lowerPath && lowerPath.length > 0) return lowerPath
        }
        return ""
    }

    function filterTagApps(apps) {
        if (!apps || apps.length === 0) return []
        if (!root.deduplicateTagIcons) return apps
        let seen = ({})
        let out = []
        for (let i = 0; i < apps.length; i++) {
            let key = apps[i].toLowerCase()
            if (!seen[key]) {
                seen[key] = true
                out.push(apps[i])
            }
        }
        return out
    }

    // --- DWL status reader ---
    Process {
        id: dwlProc
        command: ["dwlmsg", "-w", "-t", "-l", "-c", "-A"]
        running: true
        stdout: SplitParser {
            onRead: data => root.parseDwlLine(data)
        }
    }

    function parseDwlLine(line) {
        let raw = line.replace(/\r?\n$/, "")
        let firstSpace = raw.indexOf(" ")
        if (firstSpace === -1) return
        let mon = raw.slice(0, firstSpace)
        let afterMon = raw.slice(firstSpace + 1)
        let secondSpace = afterMon.indexOf(" ")
        let type = secondSpace === -1 ? afterMon : afterMon.slice(0, secondSpace)
        let rest = secondSpace === -1 ? "" : afterMon.slice(secondSpace + 1)

        let prev = root.monitors[mon] || { occ: 0, active: 0, urgent: 0, layout: "[]=", title: "", tagApps: ({}) }
        let next = Object.assign({}, prev)
        if (type === "tags") {
            let parts = rest.trim().split(" ")
            if (parts.length < 3) return
            // dwlmsg prints: <mon> tags <occ> <active> <urgent>
            next.occ = parseInt(parts[0]) || 0
            next.active = parseInt(parts[1]) || 0
            next.urgent = parseInt(parts[2]) || 0
            let nextTagApps = Object.assign({}, prev.tagApps || {})
            for (let i = 0; i < 9; i++) {
                if ((next.occ & (1 << i)) === 0) {
                    nextTagApps[i] = []
                }
            }
            next.tagApps = nextTagApps
        } else if (type === "tagapps") {
            let sp = rest.indexOf(" ")
            let tagStr = sp === -1 ? rest : rest.slice(0, sp)
            let payload = sp === -1 ? "" : rest.slice(sp + 1)
            let tagIdx = parseInt(tagStr)
            if (isNaN(tagIdx) || tagIdx < 0 || tagIdx >= 9) return
            let apps = payload.length === 0 ? [] : payload.split("\t").filter(s => s.length > 0)
            let nextTagApps = Object.assign({}, prev.tagApps || {})
            nextTagApps[tagIdx] = apps
            next.tagApps = nextTagApps
        } else if (type === "layout" && rest.length > 0) {
            next.layout = rest
        } else if (type === "title") {
            next.title = rest
        } else {
            return
        }
        let copy = Object.assign({}, root.monitors)
        copy[mon] = next
        root.monitors = copy
    }

    // --- Background clipboard watcher ---
    function decodeBase64Utf8(b64) {
        try {
            let bin = Qt.atob(b64)
            let out = []
            for (let i = 0; i < bin.length; i++) {
                out.push("%" + ("00" + bin.charCodeAt(i).toString(16)).slice(-2))
            }
            return decodeURIComponent(out.join(""))
        } catch (e) {
            return Qt.atob(b64)
        }
    }

    Process {
        id: clipWatcher
        command: ["wl-paste", "--type", "text", "--watch", "sh", "-c", "wl-paste --no-newline 2>/dev/null | base64 -w 0; echo ''"]
        running: true
        stdout: SplitParser {
            onRead: b64 => {
                let cleaned = b64.trim()
                if (!cleaned) return
                let text = root.decodeBase64Utf8(cleaned)
                if (!text || text.trim() === "") return

                let list = root.clipboardHistory.filter(item => item !== text)
                list.unshift(text)
                if (list.length > 25) list.length = 25
                root.clipboardHistory = list
            }
        }
    }

    function copyText(text) {
        Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | wl-copy", "_", text])
    }

    // --- Flush Top Bar ---
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: barWindow
            required property var modelData
            screen: modelData

            property var monData: root.monitors[modelData.name] || { occ: 0, active: 1, urgent: 0, layout: "[]=", title: "", tagApps: ({}) }
            property var sink: Pipewire.defaultAudioSink
            property var bat: UPower.displayDevice

            anchors {
                top: true
                left: true
                right: true
            }
            implicitHeight: 34
            color: "#f0181825"

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: "#313244"
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 6

                // Left: Clickable Layout Switcher
                Rectangle {
                    implicitWidth: 28
                    implicitHeight: 28
                    radius: 8
                    color: layoutMouse.containsMouse ? "#313244" : "transparent"
                    Layout.rightMargin: 2

                    Text {
                        anchors.centerIn: parent
                        text: root.layoutIcon(monData.layout)
                        color: "#a6e3a1"
                        font.pixelSize: 15
                    }

                    MouseArea {
                        id: layoutMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.cycleLayout(monData.layout)
                    }
                }

                // SketchyBar-style shared track for DWL workspace pills
                Rectangle {
                    visible: (monData.active | monData.occ | monData.urgent) !== 0
                    implicitWidth: workspacesRow.implicitWidth + 10
                    implicitHeight: 28
                    radius: 8
                    color: "#181825"
                    border.width: 1
                    border.color: "#313244"

                    RowLayout {
                        id: workspacesRow
                        anchors.centerIn: parent
                        spacing: 8

                        Repeater {
                            model: 9
                            Rectangle {
                                id: tagPill
                                property int bit: 1 << index
                                property bool isActive: (monData.active & bit) !== 0
                                property bool isOccupied: (monData.occ & bit) !== 0
                                property bool isUrgent: (monData.urgent & bit) !== 0
                                property var rawApps: (monData.tagApps && monData.tagApps[index]) ? monData.tagApps[index] : []
                                property var tagIcons: root.filterTagApps(rawApps)
                                property bool showIcons: (isActive || isOccupied || isUrgent) && tagIcons.length > 0

                                visible: isActive || isOccupied || isUrgent
                                implicitWidth: tagPillRow.implicitWidth
                                implicitHeight: 22
                                radius: 6
                                color: isUrgent
                                    ? "#f38ba8"
                                    : (isActive
                                        ? (tagMouse.containsMouse ? "#9fc2fc" : "#89b4fa")
                                        : (tagMouse.containsMouse ? "#313244" : "transparent"))
                                border.width: 1
                                border.color: (!isActive && !isUrgent && tagMouse.containsMouse)
                                    ? Qt.rgba(0.537, 0.706, 0.980, 0.75)
                                    : "transparent"

                                Row {
                                    id: tagPillRow
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    height: parent.height

                                    Item {
                                        width: Math.max(24, tagNumText.implicitWidth + 14)
                                        height: parent.height

                                        Text {
                                            id: tagNumText
                                            anchors.centerIn: parent
                                            text: index + 1
                                            color: (tagPill.isActive || tagPill.isUrgent) ? "#11111b" : "#cdd6f4"
                                            font.pixelSize: 12
                                            font.bold: tagPill.isActive || tagPill.isUrgent || tagPill.isOccupied
                                        }
                                    }

                                    Rectangle {
                                        visible: tagPill.showIcons
                                        anchors.verticalCenter: parent.verticalCenter
                                        implicitWidth: iconBadgeRow.implicitWidth + 10
                                        height: parent.height
                                        radius: 6
                                        color: tagPill.isUrgent
                                            ? "#f5c2e7"
                                            : (tagPill.isActive
                                                ? (tagMouse.containsMouse ? "#dce0e8" : "#cdd6f4")
                                                : (tagMouse.containsMouse ? "#6c7086" : "#585b70"))

                                        Row {
                                            id: iconBadgeRow
                                            anchors.centerIn: parent
                                            spacing: 4

                                            Repeater {
                                                model: tagPill.tagIcons

                                                Item {
                                                    id: iconSlot
                                                    required property string modelData
                                                    property string iconPath: root.resolveAppIcon(modelData)

                                                    width: 16
                                                    height: 16

                                                    IconImage {
                                                        anchors.centerIn: parent
                                                        implicitSize: 16
                                                        visible: iconSlot.iconPath !== ""
                                                        source: iconSlot.iconPath
                                                    }

                                                    Rectangle {
                                                        anchors.centerIn: parent
                                                        width: 16
                                                        height: 16
                                                        radius: 8
                                                        visible: iconSlot.iconPath === ""
                                                        color: "#1e1e2e"

                                                        Text {
                                                            anchors.centerIn: parent
                                                            text: iconSlot.modelData.length > 0 ? iconSlot.modelData.charAt(0).toUpperCase() : "?"
                                                            color: "#cdd6f4"
                                                            font.pixelSize: 10
                                                            font.bold: true
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                MouseArea {
                                    id: tagMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.switchTag(index)
                                }
                            }
                        }
                    }
                }

                // Center: Window title
                Text {
                    text: monData.title
                    color: "#cdd6f4"
                    font.pixelSize: 12
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    Layout.fillWidth: true
                }

                // Right: System Tray
                RowLayout {
                    visible: SystemTray.items.values.length > 0
                    spacing: 4

                    Repeater {
                        model: SystemTray.items

                        Rectangle {
                            id: trayItem
                            required property var modelData
                            implicitWidth: 24
                            implicitHeight: 24
                            radius: 5
                            color: trayMouse.containsMouse ? "#252536" : "transparent"

                            IconImage {
                                anchors.centerIn: parent
                                implicitSize: 16
                                source: trayItem.modelData.icon
                            }

                            MouseArea {
                                id: trayMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                onClicked: mouse => {
                                    let item = trayItem.modelData
                                    let pos = trayItem.mapToItem(null, mouse.x, mouse.y)
                                    if (mouse.button === Qt.RightButton || (mouse.button === Qt.LeftButton && item.onlyMenu)) {
                                        if (item.hasMenu) {
                                            item.display(barWindow, Math.round(pos.x), Math.round(pos.y))
                                        }
                                    } else if (mouse.button === Qt.MiddleButton) {
                                        item.secondaryActivate()
                                    } else {
                                        item.activate()
                                    }
                                }
                                onWheel: wheel => {
                                    if (wheel.angleDelta.y !== 0) {
                                        trayItem.modelData.scroll(wheel.angleDelta.y, false)
                                        wheel.accepted = true
                                    }
                                }
                            }
                        }
                    }
                }

                // Right: Notification bell + DND toggle
                Rectangle {
                    implicitWidth: notifRow.implicitWidth + 12
                    implicitHeight: 26
                    radius: 6
                    color: root.notificationsOpen ? "#45475a" : (notifMouse.containsMouse ? "#252536" : "transparent")

                    RowLayout {
                        id: notifRow
                        anchors.centerIn: parent
                        spacing: 4

                        Text {
                            text: notifService.dnd ? "󰂛" : (notifService.unreadCount > 0 ? "󱅫" : "󰂚")
                            color: notifService.dnd ? "#6c7086" : (notifService.unreadCount > 0 ? "#89b4fa" : "#cdd6f4")
                            font.pixelSize: 15
                        }

                        Rectangle {
                            visible: notifService.unreadCount > 0
                            implicitWidth: Math.max(16, badgeText.implicitWidth + 6)
                            implicitHeight: 16
                            radius: 8
                            color: notifService.dnd ? "#585b70" : "#f38ba8"

                            Text {
                                id: badgeText
                                anchors.centerIn: parent
                                text: notifService.unreadCount > 99 ? "99+" : String(notifService.unreadCount)
                                color: "#11111b"
                                font.pixelSize: 10
                                font.bold: true
                            }
                        }
                    }

                    MouseArea {
                        id: notifMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) {
                                notifService.toggleDnd()
                            } else {
                                root.panelOpen = false
                                root.calendarOpen = false
                                root.notificationsOpen = !root.notificationsOpen
                            }
                        }
                    }
                }

                // Right: Unified status pill (Control Center)
                Rectangle {
                    implicitWidth: statusRow.implicitWidth + 16
                    implicitHeight: 24
                    radius: 6
                    color: root.panelOpen ? "#45475a" : "#252536"

                    RowLayout {
                        id: statusRow
                        anchors.centerIn: parent
                        spacing: 10

                        Text {
                            text: Networking.wifiEnabled ? "󰤨" : "󰤭"
                            color: Networking.wifiEnabled ? "#89b4fa" : "#6c7086"
                            font.pixelSize: 15
                        }

                        RowLayout {
                            spacing: 4
                            Text {
                                text: root.volIcon(sink)
                                color: (sink && sink.audio && sink.audio.muted) ? "#f38ba8" : "#cdd6f4"
                                font.pixelSize: 15
                            }
                            Text {
                                text: (sink && sink.audio) ? Math.round(sink.audio.volume * 100) + "%" : "--"
                                color: (sink && sink.audio && sink.audio.muted) ? "#f38ba8" : "#cdd6f4"
                                font.pixelSize: 12
                            }
                        }

                        RowLayout {
                            visible: bat && bat.ready
                            spacing: 4
                            property int pct: bat ? Math.round(bat.percentage * 100) : 0
                            property bool charging: bat && bat.state === UPowerDeviceState.Charging
                            property color batColor: charging ? "#a6e3a1" : (pct <= 20 ? "#f38ba8" : "#cdd6f4")

                            Text {
                                text: root.batIcon(bat)
                                color: parent.batColor
                                font.pixelSize: 15
                            }
                            Text {
                                text: parent.pct + "%"
                                color: parent.batColor
                                font.pixelSize: 12
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.calendarOpen = false
                            root.notificationsOpen = false
                            root.panelOpen = !root.panelOpen
                        }
                        onWheel: wheel => {
                            if (!sink || !sink.audio || wheel.angleDelta.y === 0) return
                            let step = wheel.angleDelta.y > 0 ? 0.05 : -0.05
                            sink.audio.volume = Math.max(0, Math.min(1, sink.audio.volume + step))
                            wheel.accepted = true
                        }
                    }
                }

                // Right: Clickable Clock + Calendar toggle
                Rectangle {
                    implicitWidth: clockCol.implicitWidth + 14
                    implicitHeight: 30
                    radius: 6
                    color: root.calendarOpen ? "#45475a" : (clockMouse.containsMouse ? "#252536" : "transparent")

                    ColumnLayout {
                        id: clockCol
                        anchors.centerIn: parent
                        spacing: -1

                        Text {
                            text: Qt.formatDateTime(clock.date, "hh:mm AP")
                            color: "#cdd6f4"
                            font.pixelSize: 12
                            font.bold: true
                            lineHeight: 0.9
                            Layout.alignment: Qt.AlignHCenter
                        }

                        Text {
                            text: Qt.formatDateTime(clock.date, "ddd, MMM d")
                            color: "#a6adc8"
                            font.pixelSize: 10
                            lineHeight: 0.9
                            Layout.alignment: Qt.AlignHCenter
                        }
                    }

                    MouseArea {
                        id: clockMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.panelOpen = false
                            root.notificationsOpen = false
                            root.calendarOpen = !root.calendarOpen
                        }
                    }
                }
            }
        }
    }

    // --- Unified Control Center ---
    ControlCenter {
        open: root.panelOpen
        wifiDevice: root.wifiDevice
        clipboardHistory: root.clipboardHistory
        onCloseRequested: root.panelOpen = false
        onCopyItem: text => {
            root.copyText(text)
            root.panelOpen = false
        }
        onDeleteClipItem: idx => {
            let copy = root.clipboardHistory.slice()
            copy.splice(idx, 1)
            root.clipboardHistory = copy
        }
        onClearClipboard: root.clipboardHistory = []
    }

    // --- Calendar Popup ---
    CalendarPopup {
        open: root.calendarOpen
        onCloseRequested: root.calendarOpen = false
    }

    // --- Notifications ---
    NotificationService {
        id: notifService
    }

    NotificationPopups {
        service: notifService
    }

    NotificationCenter {
        id: notifCenter
        service: notifService
        isOpen: root.notificationsOpen
        onCloseRequested: root.notificationsOpen = false
    }
}
