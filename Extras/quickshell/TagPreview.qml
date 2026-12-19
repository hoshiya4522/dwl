import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: preview

    property var targetScreen: null
    property bool isShown: false
    property int tagIndex: -1
    property bool isActive: false
    property bool isOccupied: false
    property bool isUrgent: false
    property string layoutSym: ""
    property string focusedTitle: ""
    property var tagApps: []
    property real anchorCenterX: 140
    property var resolveIconFn: null

    readonly property int cardWidth: 210

    screen: targetScreen
    visible: isShown && tagIndex >= 0 && (isActive || isOccupied || isUrgent) && targetScreen !== null
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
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

    property var groupedApps: {
        if (!tagApps || tagApps.length === 0) return []
        let map = ({})
        let order = []
        for (let i = 0; i < tagApps.length; i++) {
            let raw = tagApps[i]
            if (!raw) continue
            let key = raw.toLowerCase()
            if (!map[key]) {
                let icon = ""
                if (resolveIconFn) {
                    icon = resolveIconFn(raw)
                }
                let entry = { id: raw, name: shortAppName(raw), count: 1, iconPath: icon }
                map[key] = entry
                order.push(entry)
            } else {
                map[key].count += 1
            }
        }
        return order
    }

    function shortAppName(appId) {
        if (!appId) return "App"
        let s = appId.trim()
        if (s.indexOf(".") !== -1) {
            let parts = s.split(".")
            let last = parts[parts.length - 1]
            if (last && last.length > 0) s = last
        }
        return s.length > 0 ? s.charAt(0).toUpperCase() + s.slice(1) : appId
    }

    Rectangle {
        id: card
        width: preview.cardWidth
        implicitHeight: col.implicitHeight + 24
        radius: 14
        color: "#ee181825"
        border.width: 1
        border.color: preview.isUrgent ? "#f38ba8" : "#313244"

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            // Empty state
            Text {
                visible: preview.groupedApps.length === 0
                text: "Empty"
                color: "#a6adc8"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize
                Layout.alignment: Qt.AlignHCenter
            }

            // App rows: icon + name + blue count pill
            Repeater {
                model: preview.groupedApps

                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 10

                    IconImage {
                        implicitSize: 22
                        visible: modelData.iconPath !== ""
                        source: modelData.iconPath
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Rectangle {
                        width: 22
                        height: 22
                        radius: 6
                        visible: modelData.iconPath === ""
                        color: "#313244"
                        Layout.alignment: Qt.AlignVCenter

                        Text {
                            anchors.centerIn: parent
                            text: modelData.name.length > 0 ? modelData.name.charAt(0).toUpperCase() : "?"
                            color: "#cdd6f4"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                        }
                    }

                    Text {
                        text: modelData.name
                        color: "#cdd6f4"
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                    }

                    Rectangle {
                        implicitWidth: Math.max(24, countText.implicitWidth + 12)
                        implicitHeight: 24
                        radius: 7
                        color: "#748ffc"
                        Layout.alignment: Qt.AlignVCenter

                        Text {
                            id: countText
                            anchors.centerIn: parent
                            text: String(modelData.count)
                            color: "#11111b"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                        }
                    }
                }
            }
        }
    }
}
