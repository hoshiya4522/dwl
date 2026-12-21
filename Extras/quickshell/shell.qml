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
        objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource]
    }

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
    }

    // --- DWL click actions (requires dwl IPC patch + dwlmsg) ---
    function switchTag(tagIndex) {
        Quickshell.execDetached(["dwlmsg", "-s", "-t", String(tagIndex)])
    }

    function cycleTag(monData, step) {
        if (!monData || step === 0) return
        let dir = step > 0 ? 1 : -1
        let active = monData.active || 0
        let occ = monData.occ || 0
        let urgent = monData.urgent || 0
        let mask = active | occ | urgent

        let visibleTags = []
        for (let i = 0; i < 9; i++) {
            if ((mask & (1 << i)) !== 0) visibleTags.push(i)
        }

        let currentTag = -1
        for (let i = 0; i < 9; i++) {
            if ((active & (1 << i)) !== 0) {
                currentTag = i
                break
            }
        }
        if (currentTag === -1) currentTag = visibleTags.length > 0 ? visibleTags[0] : 0

        if (visibleTags.length > 1) {
            let pos = visibleTags.indexOf(currentTag)
            if (pos === -1) pos = 0
            let nextPos = (pos + dir + visibleTags.length) % visibleTags.length
            root.switchTag(visibleTags[nextPos])
        } else {
            let nextTag = (currentTag + dir + 9) % 9
            root.switchTag(nextTag)
        }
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
        command: ["stdbuf", "-oL", "dwlmsg", "-w", "-t", "-l", "-c", "-A", "-v"]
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

        let prev = root.monitors[mon] || { occ: 0, active: 0, urgent: 0, layout: "[]=", title: "", tagApps: ({}), barVisible: true }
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
        } else if (type === "toggle") {
            let currentlyVisible = prev.barVisible !== false
            next.barVisible = !currentlyVisible
            if (currentlyVisible) {
                root.panelOpen = false
                root.calendarOpen = false
                root.notificationsOpen = false
            }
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

    function removeClipFileIfUnused(path, list) {
        if (!path) return
        for (let i = 0; i < list.length; i++) {
            let entry = list[i]
            if (entry && typeof entry === "object" && entry.type === "image" && entry.path === path) {
                return
            }
        }
        Quickshell.execDetached(["rm", "-f", "--", path])
    }

    function deleteClipItem(idx) {
        if (idx < 0 || idx >= root.clipboardHistory.length) return
        let copy = root.clipboardHistory.slice()
        let removed = copy.splice(idx, 1)[0]
        root.clipboardHistory = copy
        if (removed && typeof removed === "object" && removed.type === "image" && removed.path) {
            root.removeClipFileIfUnused(removed.path, copy)
        }
    }

    function clearClipboard() {
        let old = root.clipboardHistory.slice()
        root.clipboardHistory = []
        let paths = []
        for (let i = 0; i < old.length; i++) {
            let entry = old[i]
            if (entry && typeof entry === "object" && entry.type === "image" && entry.path && paths.indexOf(entry.path) === -1) {
                paths.push(entry.path)
            }
        }
        if (paths.length > 0) {
            Quickshell.execDetached(["rm", "-f", "--"].concat(paths))
        }
    }

    Process {
        id: clipWatcher
        command: [
            "wl-paste", "--watch", "sh", "-c",
            "dir=\"${XDG_RUNTIME_DIR:-/tmp}/qs-clip\"; mkdir -p \"$dir\"; " +
            "types=$(wl-paste --list-types 2>/dev/null); [ -z \"$types\" ] && exit 0; " +
            "img_mime=''; ext=''; " +
            "for m in image/png image/jpeg image/webp; do " +
            "  if printf '%s\\n' \"$types\" | grep -qx \"$m\"; then " +
            "    img_mime=\"$m\"; " +
            "    case \"$m\" in image/png) ext=png;; image/jpeg) ext=jpg;; image/webp) ext=webp;; esac; " +
            "    break; " +
            "  fi; " +
            "done; " +
            "if [ -n \"$img_mime\" ]; then " +
            "  tmp=\"$dir/.tmp.$$\"; " +
            "  if wl-paste --type \"$img_mime\" > \"$tmp\" 2>/dev/null && [ -s \"$tmp\" ]; then " +
            "    hash=$(sha256sum \"$tmp\" | cut -d' ' -f1); " +
            "    out=\"$dir/$hash.$ext\"; " +
            "    if [ -f \"$out\" ]; then rm -f \"$tmp\"; else mv -f \"$tmp\" \"$out\"; fi; " +
            "    dims=''; " +
            "    if command -v identify >/dev/null 2>&1; then dims=$(identify -format '%wx%h' \"$out[0]\" 2>/dev/null || true); fi; " +
            "    printf 'IMG:%s:%s:%s\\n' \"$img_mime\" \"$dims\" \"$out\"; " +
            "  else rm -f \"$tmp\"; fi; " +
            "  exit 0; " +
            "fi; " +
            "if printf '%s\\n' \"$types\" | grep -qE '^(text/|UTF8_STRING$|STRING$|TEXT$)'; then " +
            "  b64=$(wl-paste --no-newline 2>/dev/null | base64 -w 0); " +
            "  [ -n \"$b64\" ] && printf 'TXT:%s\\n' \"$b64\"; " +
            "fi"
        ]
        running: true
        stdout: SplitParser {
            onRead: line => {
                let raw = line.replace(/\r?\n$/, "")
                if (!raw) return

                if (raw.startsWith("IMG:")) {
                    let rest = raw.slice(4)
                    let c1 = rest.indexOf(":")
                    if (c1 === -1) return
                    let mime = rest.slice(0, c1)
                    let rest2 = rest.slice(c1 + 1)
                    let c2 = rest2.indexOf(":")
                    if (c2 === -1) return
                    let dims = rest2.slice(0, c2)
                    let path = rest2.slice(c2 + 1)
                    if (!path) return

                    let fmt = mime.indexOf("/") !== -1 ? mime.split("/")[1].toUpperCase() : "IMG"
                    let label = dims ? ("Image (" + fmt + " · " + dims + ")") : ("Image (" + fmt + ")")
                    let entry = { type: "image", path: path, mime: mime, label: label }

                    let list = root.clipboardHistory.filter(item =>
                        !(item && typeof item === "object" && item.type === "image" && item.path === path)
                    )
                    list.unshift(entry)
                    while (list.length > 25) {
                        let dropped = list.pop()
                        if (dropped && typeof dropped === "object" && dropped.type === "image" && dropped.path) {
                            root.removeClipFileIfUnused(dropped.path, list)
                        }
                    }
                    root.clipboardHistory = list
                } else if (raw.startsWith("TXT:")) {
                    let cleaned = raw.slice(4).trim()
                    if (!cleaned) return
                    let text = root.decodeBase64Utf8(cleaned)
                    if (!text || text.trim() === "") return

                    let entry = { type: "text", text: text, mime: "text/plain" }
                    let list = root.clipboardHistory.filter(item => {
                        if (typeof item === "string") return item !== text
                        if (item && typeof item === "object" && item.type === "text") return item.text !== text
                        return true
                    })
                    list.unshift(entry)
                    while (list.length > 25) {
                        let dropped = list.pop()
                        if (dropped && typeof dropped === "object" && dropped.type === "image" && dropped.path) {
                            root.removeClipFileIfUnused(dropped.path, list)
                        }
                    }
                    root.clipboardHistory = list
                }
            }
        }
    }

    function copyText(text) {
        Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | wl-copy", "_", text])
    }

    function copyItem(item) {
        if (typeof item === "string") {
            root.copyText(item)
        } else if (item && typeof item === "object") {
            if (item.type === "image" && item.path) {
                Quickshell.execDetached(["sh", "-c", "wl-copy --type \"$1\" < \"$2\"", "_", item.mime || "image/png", item.path])
            } else if (item.type === "text" && item.text !== undefined) {
                root.copyText(String(item.text))
            }
        }
    }

    // --- Flush Top Bar ---
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: barWindow
            required property var modelData
            screen: modelData

            property var monData: root.monitors[modelData.name] || { occ: 0, active: 1, urgent: 0, layout: "[]=", title: "", tagApps: ({}), barVisible: true }
            visible: monData.barVisible !== false
            property var sink: Pipewire.defaultAudioSink
            property var bat: UPower.displayDevice

            property int hoveredTagIndex: -1
            property int shownPreviewTag: -1
            property real hoveredTagCenterX: 140
            property bool anyPopupOpen: root.panelOpen || root.calendarOpen || root.notificationsOpen

            onAnyPopupOpenChanged: {
                if (anyPopupOpen) {
                    hoveredTagIndex = -1
                    shownPreviewTag = -1
                    previewShowTimer.stop()
                }
            }

            onVisibleChanged: {
                if (!visible) {
                    hoveredTagIndex = -1
                    shownPreviewTag = -1
                    previewShowTimer.stop()
                }
            }

            Timer {
                id: previewShowTimer
                interval: 180
                repeat: false
                onTriggered: {
                    if (barWindow.hoveredTagIndex >= 0 && !barWindow.anyPopupOpen) {
                        barWindow.shownPreviewTag = barWindow.hoveredTagIndex
                    }
                }
            }

            property bool batHovered: false
            property bool showBatTip: false
            property real batAnchorCenterX: 1600

            Timer {
                id: batTipShowTimer
                interval: 140
                repeat: false
                onTriggered: {
                    if (barWindow.batHovered && !barWindow.anyPopupOpen) {
                        barWindow.showBatTip = true
                    }
                }
            }

            BatteryTooltip {
                targetScreen: barWindow.modelData
                bat: barWindow.bat
                isShown: barWindow.visible && barWindow.showBatTip && !barWindow.anyPopupOpen
                anchorCenterX: barWindow.batAnchorCenterX
            }

            TagPreview {
                targetScreen: barWindow.modelData
                isShown: barWindow.visible && barWindow.shownPreviewTag >= 0 && !barWindow.anyPopupOpen
                tagIndex: barWindow.shownPreviewTag
                isActive: barWindow.shownPreviewTag >= 0 && (barWindow.monData.active & (1 << barWindow.shownPreviewTag)) !== 0
                isOccupied: barWindow.shownPreviewTag >= 0 && (barWindow.monData.occ & (1 << barWindow.shownPreviewTag)) !== 0
                isUrgent: barWindow.shownPreviewTag >= 0 && (barWindow.monData.urgent & (1 << barWindow.shownPreviewTag)) !== 0
                layoutSym: barWindow.monData.layout || ""
                focusedTitle: barWindow.monData.title || ""
                tagApps: (barWindow.shownPreviewTag >= 0 && barWindow.monData.tagApps && barWindow.monData.tagApps[barWindow.shownPreviewTag])
                    ? barWindow.monData.tagApps[barWindow.shownPreviewTag]
                    : []
                anchorCenterX: barWindow.hoveredTagCenterX
                resolveIconFn: root.resolveAppIcon
            }

            anchors {
                top: true
                left: true
                right: true
            }
            implicitHeight: Theme.barHeight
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
                    implicitWidth: Math.max(30, Theme.fontSizeIcon + 14)
                    implicitHeight: Theme.barHeight - 8
                    radius: 8
                    color: layoutMouse.containsMouse ? "#313244" : "transparent"
                    Layout.rightMargin: 2

                    Text {
                        anchors.centerIn: parent
                        text: root.layoutIcon(monData.layout)
                        color: "#a6e3a1"
                        font.pixelSize: Theme.fontSizeIcon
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
                    id: workspacesTrack
                    visible: (monData.active | monData.occ | monData.urgent) !== 0
                    implicitWidth: workspacesRow.implicitWidth + 10
                    implicitHeight: Theme.barHeight - 8
                    radius: 8
                    color: "#181825"
                    border.width: 1
                    border.color: "#313244"

                    property int wheelAccum: 0

                    Timer {
                        id: wheelResetTimer
                        interval: 250
                        repeat: false
                        onTriggered: workspacesTrack.wheelAccum = 0
                    }

                    WheelHandler {
                        id: workspacesWheel
                        orientation: Qt.Vertical
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: event => {
                            let dy = event.angleDelta.y
                            if (dy === 0) return
                            // Flip sign if opposite direction accumulated
                            if ((workspacesTrack.wheelAccum > 0 && dy < 0) || (workspacesTrack.wheelAccum < 0 && dy > 0)) {
                                workspacesTrack.wheelAccum = 0
                            }
                            workspacesTrack.wheelAccum += dy
                            wheelResetTimer.restart()
                            if (Math.abs(workspacesTrack.wheelAccum) >= 120) {
                                // Wheel up (positive dy) -> previous tag (-1); wheel down (negative dy) -> next tag (+1)
                                let step = workspacesTrack.wheelAccum > 0 ? -1 : 1
                                workspacesTrack.wheelAccum = 0
                                wheelResetTimer.stop()
                                root.cycleTag(barWindow.monData, step)
                            }
                            event.accepted = true
                        }
                    }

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
                                implicitHeight: Theme.barHeight - 14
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
                                            font.pixelSize: Theme.fontSize - 1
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
                                                            font.pixelSize: Theme.fontSizeSmall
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
                                    onEntered: {
                                        if (barWindow.anyPopupOpen) return
                                        barWindow.hoveredTagCenterX = tagPill.mapToItem(null, tagPill.width / 2, 0).x
                                        barWindow.hoveredTagIndex = index
                                        if (barWindow.shownPreviewTag >= 0) {
                                            barWindow.shownPreviewTag = index
                                        } else {
                                            previewShowTimer.restart()
                                        }
                                    }
                                    onExited: {
                                        if (barWindow.hoveredTagIndex === index) {
                                            previewShowTimer.stop()
                                            barWindow.hoveredTagIndex = -1
                                            barWindow.shownPreviewTag = -1
                                        }
                                    }
                                    onClicked: {
                                        previewShowTimer.stop()
                                        barWindow.hoveredTagIndex = -1
                                        barWindow.shownPreviewTag = -1
                                        root.switchTag(index)
                                    }
                                }
                            }
                        }
                    }
                }

                // Center: Window title pill
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Rectangle {
                        id: titlePill
                        property string activeAppIcon: {
                            let appId = ""
                            if (ToplevelManager.activeToplevel && ToplevelManager.activeToplevel.appId) {
                                appId = ToplevelManager.activeToplevel.appId
                            }
                            if (!appId && monData.tagApps) {
                                let titleLower = (monData.title || "").toLowerCase()
                                let activeApps = []
                                for (let i = 0; i < 9; i++) {
                                    if ((monData.active & (1 << i)) !== 0 && monData.tagApps[i]) {
                                        activeApps = activeApps.concat(monData.tagApps[i])
                                    }
                                }
                                if (activeApps.length === 1) {
                                    appId = activeApps[0]
                                } else if (activeApps.length > 1) {
                                    for (let j = 0; j < activeApps.length; j++) {
                                        let candidate = activeApps[j]
                                        if (!candidate) continue
                                        let shortName = candidate.split(".").pop().toLowerCase()
                                        if (shortName && titleLower.indexOf(shortName) !== -1) {
                                            appId = candidate
                                            break
                                        }
                                    }
                                    if (!appId) appId = activeApps[0]
                                }
                            }
                            return root.resolveAppIcon(appId)
                        }
                        visible: Boolean(monData.title && monData.title.trim().length > 0) && parent.width > 40
                        anchors.centerIn: parent
                        width: Math.min(parent.width - 16, Math.max(0, titleRow.implicitWidth + 24), 520)
                        height: Theme.barHeight - 10
                        radius: 7
                        color: Qt.rgba(0.192, 0.196, 0.267, 0.55)
                        border.width: 1
                        border.color: Qt.rgba(0.804, 0.839, 0.957, 0.08)

                        RowLayout {
                            id: titleRow
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 10
                            anchors.rightMargin: 12
                            spacing: 7

                            IconImage {
                                visible: titlePill.activeAppIcon !== ""
                                implicitSize: 15
                                source: titlePill.activeAppIcon
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Rectangle {
                                visible: titlePill.activeAppIcon === ""
                                width: 8
                                height: 8
                                radius: 4
                                Layout.alignment: Qt.AlignVCenter
                                color: {
                                    let palette = ["#f38ba8", "#fab387", "#f9e2af", "#a6e3a1", "#89dceb", "#89b4fa", "#cba6f7", "#f5c2e7"]
                                    let s = (monData.title || "")
                                    let h = 0
                                    for (let i = 0; i < s.length; i++) {
                                        h = (h * 31 + s.charCodeAt(i)) & 0x7fffffff
                                    }
                                    return palette[h % palette.length]
                                }
                            }

                            Text {
                                id: titleText
                                text: monData.title || ""
                                color: "#cdd6f4"
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSize
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }
                    }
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
                    implicitHeight: Theme.barHeight - 10
                    radius: 6
                    color: root.notificationsOpen ? "#45475a" : (notifMouse.containsMouse ? "#252536" : "transparent")

                    RowLayout {
                        id: notifRow
                        anchors.centerIn: parent
                        spacing: 4

                        Text {
                            text: notifService.dnd ? "󰂛" : (notifService.unreadCount > 0 ? "󱅫" : "󰂚")
                            color: notifService.dnd ? "#6c7086" : (notifService.unreadCount > 0 ? "#89b4fa" : "#cdd6f4")
                            font.pixelSize: Theme.fontSizeIcon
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
                                font.pixelSize: Theme.fontSizeSmall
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
                                let willOpen = !root.notificationsOpen
                                root.notificationsOpen = willOpen
                                if (willOpen) {
                                    notifService.dismissAllPopups()
                                }
                            }
                        }
                    }
                }

                // Right: Unified status pill (Control Center)
                Rectangle {
                    implicitWidth: statusRow.implicitWidth + 16
                    implicitHeight: Theme.barHeight - 10
                    radius: 6
                    color: root.panelOpen ? "#45475a" : "#252536"

                    RowLayout {
                        id: statusRow
                        anchors.centerIn: parent
                        spacing: 10

                        Text {
                            text: Networking.wifiEnabled ? "󰤨" : "󰤭"
                            color: Networking.wifiEnabled ? "#89b4fa" : "#6c7086"
                            font.pixelSize: Theme.fontSizeIcon
                        }

                        RowLayout {
                            spacing: 4
                            Text {
                                text: root.volIcon(sink)
                                color: (sink && sink.audio && sink.audio.muted) ? "#f38ba8" : "#cdd6f4"
                                font.pixelSize: Theme.fontSizeIcon
                            }
                            Text {
                                text: (sink && sink.audio) ? Math.round(sink.audio.volume * 100) + "%" : "--"
                                color: (sink && sink.audio && sink.audio.muted) ? "#f38ba8" : "#cdd6f4"
                                font.pixelSize: Theme.fontSize
                            }
                        }

                        RowLayout {
                            id: batItem
                            visible: bat && bat.ready
                            spacing: 4
                            property int pct: bat ? Math.round(bat.percentage * 100) : 0
                            property bool charging: bat && bat.state === UPowerDeviceState.Charging
                            property color batColor: charging ? "#a6e3a1" : (pct <= 20 ? "#f38ba8" : "#cdd6f4")

                            HoverHandler {
                                id: batHover
                                onHoveredChanged: {
                                    barWindow.batHovered = hovered
                                    if (hovered) {
                                        let pos = batItem.mapToItem(barWindow.contentItem, batItem.width / 2, 0)
                                        barWindow.batAnchorCenterX = pos.x
                                        batTipShowTimer.restart()
                                    } else {
                                        batTipShowTimer.stop()
                                        barWindow.showBatTip = false
                                    }
                                }
                            }

                            Text {
                                text: root.batIcon(bat)
                                color: parent.batColor
                                font.pixelSize: Theme.fontSizeIcon
                            }
                            Text {
                                text: parent.pct + "%"
                                color: parent.batColor
                                font.pixelSize: Theme.fontSize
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
                    id: clockPill
                    property bool showTimerOnHover: clockMouse.containsMouse && timerService.anyActive
                    readonly property bool alarmRinging: Boolean(timerService.alarmRinging)
                    readonly property color alarmColor: timerService.alarmSource === "pomo"
                        ? "#f38ba8"
                        : (timerService.alarmSource === "alarm" ? "#f9e2af" : "#fab387")
                    property real alarmPulse: 0.0

                    SequentialAnimation on alarmPulse {
                        running: clockPill.alarmRinging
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

                    implicitWidth: Math.max(clockCol.implicitWidth, normalTimeMetrics.width, normalDateMetrics.width) + 20
                    implicitHeight: Math.min(Theme.barHeight - 4, Math.max(Theme.barHeight - 6, clockCol.implicitHeight + 10))
                    radius: 7
                    color: {
                        if (clockPill.alarmRinging) {
                            return Qt.rgba(
                                clockPill.alarmColor.r,
                                clockPill.alarmColor.g,
                                clockPill.alarmColor.b,
                                (clockMouse.containsMouse ? 0.28 : 0.16) + 0.16 * clockPill.alarmPulse
                            )
                        }
                        return root.calendarOpen ? "#45475a" : (clockMouse.containsMouse ? "#252536" : "transparent")
                    }
                    border.width: clockPill.alarmRinging ? 1.5 : 0
                    border.color: clockPill.alarmRinging
                        ? Qt.rgba(
                            clockPill.alarmColor.r,
                            clockPill.alarmColor.g,
                            clockPill.alarmColor.b,
                            0.45 + 0.55 * clockPill.alarmPulse
                        )
                        : "transparent"

                    TextMetrics {
                        id: normalTimeMetrics
                        font.pixelSize: Theme.fontSizeTitle - 1
                        font.bold: true
                        text: Qt.formatDateTime(clock.date, "hh:mm AP")
                    }

                    TextMetrics {
                        id: normalDateMetrics
                        font.pixelSize: Theme.fontSizeSecondary - 1
                        text: Qt.formatDateTime(clock.date, "ddd, MMM d")
                    }

                    // Countdown progress border (Pomodoro / Timer only)
                    Canvas {
                        id: clockProgressCanvas
                        anchors.fill: parent
                        visible: timerService.hasProgress && !clockPill.alarmRinging
                        antialiasing: true

                        property real progress: Math.max(0, Math.min(1, timerService.barProgress))
                        property bool isBreak: timerService.barPhase === "shortBreak" || timerService.barPhase === "longBreak"
                        property color strokeColor: isBreak
                            ? (timerService.barRunning ? "#a6e3a1" : Qt.rgba(0.651, 0.890, 0.631, 0.55))
                            : (timerService.barRunning ? "#f38ba8" : Qt.rgba(0.953, 0.545, 0.659, 0.55))

                        onProgressChanged: requestPaint()
                        onStrokeColorChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onVisibleChanged: if (visible) requestPaint()

                        onPaint: {
                            let ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            if (progress <= 0 || width <= 4 || height <= 4) return

                            let lw = 2.0
                            let half = lw / 2
                            let x0 = half
                            let y0 = half
                            let w = width - lw
                            let h = height - lw
                            let r = Math.max(0, Math.min(clockPill.radius - half, w / 2, h / 2))

                            let hLen = Math.max(0, w - 2 * r)
                            let vLen = Math.max(0, h - 2 * r)
                            let arcLen = 0.5 * Math.PI * r
                            let perimeter = 2 * hLen + 2 * vLen + 4 * arcLen
                            if (perimeter <= 0) return

                            ctx.beginPath()
                            ctx.lineWidth = lw
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.strokeStyle = strokeColor

                            if (progress >= 0.999) {
                                ctx.moveTo(x0 + r, y0)
                                ctx.arc(x0 + r, y0 + r, r, -Math.PI / 2, -Math.PI, true)
                                ctx.lineTo(x0, y0 + h - r)
                                ctx.arc(x0 + r, y0 + h - r, r, Math.PI, Math.PI / 2, true)
                                ctx.lineTo(x0 + w - r, y0 + h)
                                ctx.arc(x0 + w - r, y0 + h - r, r, Math.PI / 2, 0, true)
                                ctx.lineTo(x0 + w, y0 + r)
                                ctx.arc(x0 + w - r, y0 + r, r, 0, -Math.PI / 2, true)
                                ctx.closePath()
                                ctx.stroke()
                                return
                            }

                            // Draw remaining length L starting at top-left (x0 + r, y0) moving CCW
                            // so shrinking L retreats toward the top-left corner.
                            let rem = progress * perimeter
                            ctx.moveTo(x0 + r, y0)

                            // 1. Top-left corner arc: -PI/2 -> -PI
                            if (rem > 0 && r > 0) {
                                let d = Math.min(rem, arcLen)
                                let endA = -Math.PI / 2 - (d / r)
                                ctx.arc(x0 + r, y0 + r, r, -Math.PI / 2, endA, true)
                                rem -= d
                            }
                            // 2. Left edge: down
                            if (rem > 0 && vLen > 0) {
                                let d = Math.min(rem, vLen)
                                ctx.lineTo(x0, y0 + r + d)
                                rem -= d
                            }
                            // 3. Bottom-left corner arc: PI -> PI/2
                            if (rem > 0 && r > 0) {
                                let d = Math.min(rem, arcLen)
                                let endA = Math.PI - (d / r)
                                ctx.arc(x0 + r, y0 + h - r, r, Math.PI, endA, true)
                                rem -= d
                            }
                            // 4. Bottom edge: right
                            if (rem > 0 && hLen > 0) {
                                let d = Math.min(rem, hLen)
                                ctx.lineTo(x0 + r + d, y0 + h)
                                rem -= d
                            }
                            // 5. Bottom-right corner arc: PI/2 -> 0
                            if (rem > 0 && r > 0) {
                                let d = Math.min(rem, arcLen)
                                let endA = Math.PI / 2 - (d / r)
                                ctx.arc(x0 + w - r, y0 + h - r, r, Math.PI / 2, endA, true)
                                rem -= d
                            }
                            // 6. Right edge: up
                            if (rem > 0 && vLen > 0) {
                                let d = Math.min(rem, vLen)
                                ctx.lineTo(x0 + w, y0 + h - r - d)
                                rem -= d
                            }
                            // 7. Top-right corner arc: 0 -> -PI/2
                            if (rem > 0 && r > 0) {
                                let d = Math.min(rem, arcLen)
                                let endA = -(d / r)
                                ctx.arc(x0 + w - r, y0 + r, r, 0, endA, true)
                                rem -= d
                            }
                            // 8. Top edge: left back toward (x0 + r, y0)
                            if (rem > 0 && hLen > 0) {
                                let d = Math.min(rem, hLen)
                                ctx.lineTo(x0 + w - r - d, y0)
                            }

                            ctx.stroke()
                        }
                    }

                    ColumnLayout {
                        id: clockCol
                        anchors.centerIn: parent
                        spacing: 1

                        Text {
                            text: {
                                if (clockPill.alarmRinging) {
                                    return clockMouse.containsMouse ? "󰀠 Alarm" : Qt.formatDateTime(clock.date, "hh:mm AP")
                                }
                                return clockPill.showTimerOnHover ? timerService.barTimeText : Qt.formatDateTime(clock.date, "hh:mm AP")
                            }
                            color: (clockPill.alarmRinging && clockMouse.containsMouse) ? clockPill.alarmColor : "#cdd6f4"
                            font.pixelSize: Theme.fontSizeTitle - 1
                            font.bold: true
                            lineHeight: 0.95
                            Layout.alignment: Qt.AlignHCenter
                        }

                        Text {
                            text: {
                                if (clockPill.alarmRinging) {
                                    if (clockMouse.containsMouse) {
                                        if (timerService.alarmSource === "pomo") return "Pomodoro"
                                        if (timerService.alarmSource === "timer") return "Timer"
                                        if (timerService.alarmSource === "alarm") {
                                            return (timerService.alarmTitle && String(timerService.alarmTitle).trim().length > 0)
                                                ? String(timerService.alarmTitle).trim()
                                                : "Alarm"
                                        }
                                        return "Ringing"
                                    }
                                    return "󰀠 Alarm"
                                }
                                return clockPill.showTimerOnHover ? timerService.barLabel : Qt.formatDateTime(clock.date, "ddd, MMM d")
                            }
                            elide: Text.ElideRight
                            Layout.maximumWidth: 110
                            color: {
                                if (clockPill.alarmRinging) return clockPill.alarmColor
                                if (!clockPill.showTimerOnHover) return "#a6adc8"
                                if (timerService.barMode === "stopwatch") return timerService.barRunning ? "#89b4fa" : Qt.rgba(0.537, 0.706, 0.980, 0.75)
                                if (timerService.barPhase === "shortBreak" || timerService.barPhase === "longBreak") {
                                    return timerService.barRunning ? "#a6e3a1" : Qt.rgba(0.651, 0.890, 0.631, 0.75)
                                }
                                return timerService.barRunning ? "#f38ba8" : Qt.rgba(0.953, 0.545, 0.659, 0.75)
                            }
                            font.pixelSize: Theme.fontSizeSecondary - 1
                            font.bold: clockPill.alarmRinging
                            lineHeight: 0.95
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
        onCopyItem: item => {
            root.copyItem(item)
            root.panelOpen = false
        }
        onDeleteClipItem: idx => root.deleteClipItem(idx)
        onClearClipboard: root.clearClipboard()
    }

    // --- Timer / Pomodoro / Stopwatch Service ---
    TimerService {
        id: timerService
    }

    // --- Calendar Popup ---
    CalendarPopup {
        id: calendarPopup
        open: root.calendarOpen
        timerService: timerService
        onCloseRequested: root.calendarOpen = false
    }

    // --- Always-on-top Alarm Alert Overlay ---
    AlarmOverlay {
        timerService: timerService
        onOpenRequested: {
            if (timerService.alarmSource === "pomo") calendarPopup.activeTab = 1
            else if (timerService.alarmSource === "timer") calendarPopup.activeTab = 2
            else if (timerService.alarmSource === "alarm") calendarPopup.activeTab = 4
            root.panelOpen = false
            root.notificationsOpen = false
            root.calendarOpen = true
        }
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

    // --- Brightness / Volume / Mic / Media OSD ---
    Osd {
        suppress: root.panelOpen
    }

    // --- Low Battery Alerts & Persistent Reminder Banner ---
    BatteryAlert {
    }

    // --- Charger & USB Plug/Unplug Chimes ---
    DeviceSounds {
    }
}
