import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: cal

    property bool open: false
    property var currentDate: new Date()
    property int viewYear: currentDate.getFullYear()
    property int viewMonth: currentDate.getMonth() // 0-11

    signal closeRequested()

    visible: open
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    SystemClock {
        id: calClock
        precision: SystemClock.Seconds
    }

    onOpenChanged: {
        if (open) {
            let now = new Date()
            currentDate = now
            viewYear = now.getFullYear()
            viewMonth = now.getMonth()
        }
    }

    // Build the 42-day grid (6 rows x 7 cols) for the viewed month
    property var daysModel: {
        let firstDay = new Date(viewYear, viewMonth, 1).getDay()
        let daysInMonth = new Date(viewYear, viewMonth + 1, 0).getDate()
        let daysInPrev = new Date(viewYear, viewMonth, 0).getDate()
        let today = new Date()

        let list = []
        for (let i = 0; i < 42; i++) {
            let dayNum = i - firstDay + 1
            let inMonth = true
            if (dayNum <= 0) {
                dayNum = daysInPrev + dayNum
                inMonth = false
            } else if (dayNum > daysInMonth) {
                dayNum = dayNum - daysInMonth
                inMonth = false
            }
            let isToday = inMonth
                && dayNum === today.getDate()
                && viewMonth === today.getMonth()
                && viewYear === today.getFullYear()
            list.push({ day: dayNum, inMonth: inMonth, isToday: isToday })
        }
        return list
    }

    function changeMonth(delta) {
        let d = new Date(viewYear, viewMonth + delta, 1)
        viewYear = d.getFullYear()
        viewMonth = d.getMonth()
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
        onClicked: cal.closeRequested()
    }

    // Visible Calendar Card
    Rectangle {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 36
        anchors.rightMargin: 8

        width: 280
        height: calCol.implicitHeight + 28
        radius: 12
        color: "#f5181825"
        border.color: "#313244"
        border.width: 1

        // Absorb clicks inside the card
        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: calCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 10

            // Current time and date (multiline)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Text {
                    text: Qt.formatDateTime(calClock.date, "hh:mm:ss AP")
                    color: "#cdd6f4"
                    font.pixelSize: 20
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                    Layout.fillWidth: true
                }

                Text {
                    text: Qt.formatDateTime(calClock.date, "dddd, MMMM d, yyyy")
                    color: "#a6adc8"
                    font.pixelSize: 12
                    horizontalAlignment: Text.AlignHCenter
                    Layout.fillWidth: true
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: "#313244"
            }

            // Month navigation header
            RowLayout {
                Layout.fillWidth: true

                Rectangle {
                    implicitWidth: 26
                    implicitHeight: 26
                    radius: 6
                    color: "#252536"
                    Text {
                        anchors.centerIn: parent
                        text: "‹"
                        color: "#cdd6f4"
                        font.pixelSize: 16
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cal.changeMonth(-1)
                    }
                }

                Text {
                    text: Qt.formatDate(new Date(cal.viewYear, cal.viewMonth, 1), "MMMM yyyy")
                    color: "#cdd6f4"
                    font.pixelSize: 13
                    font.bold: true
                    horizontalAlignment: Text.AlignHCenter
                    Layout.fillWidth: true

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            let now = new Date()
                            cal.viewYear = now.getFullYear()
                            cal.viewMonth = now.getMonth()
                        }
                    }
                }

                Rectangle {
                    implicitWidth: 26
                    implicitHeight: 26
                    radius: 6
                    color: "#252536"
                    Text {
                        anchors.centerIn: parent
                        text: "›"
                        color: "#cdd6f4"
                        font.pixelSize: 16
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cal.changeMonth(1)
                    }
                }
            }

            // Weekday labels
            GridLayout {
                Layout.fillWidth: true
                columns: 7
                columnSpacing: 4
                rowSpacing: 4

                Repeater {
                    model: ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"]
                    Text {
                        required property string modelData
                        text: modelData
                        color: "#89b4fa"
                        font.pixelSize: 11
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        Layout.fillWidth: true
                    }
                }

                // Day cells
                Repeater {
                    model: cal.daysModel
                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 28
                        radius: 6
                        color: modelData.isToday ? "#89b4fa" : "transparent"

                        Text {
                            anchors.centerIn: parent
                            text: modelData.day
                            color: modelData.isToday
                                ? "#11111b"
                                : (modelData.inMonth ? "#cdd6f4" : "#45475a")
                            font.pixelSize: 12
                            font.bold: modelData.isToday
                        }
                    }
                }
            }
        }
    }
}
