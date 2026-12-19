import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: cal

    property bool open: false
    property var timerService: null
    property int activeTab: 0 // 0=Calendar, 1=Pomo, 2=Timer, 3=Watch

    property var currentDate: new Date()
    property int viewYear: currentDate.getFullYear()
    property int viewMonth: currentDate.getMonth() // 0-11

    signal closeRequested()

    visible: open
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    readonly property color accentPink: "#f38ba8"
    readonly property color accentGreen: "#a6e3a1"
    readonly property color accentBlue: "#89b4fa"
    readonly property color surface0: "#252536"
    readonly property color surface1: "#313244"
    readonly property color textMain: "#cdd6f4"
    readonly property color textSub: "#a6adc8"
    readonly property color textMuted: "#6c7086"
    readonly property color textOnAccent: "#11111b"

    readonly property color pomoAccent: (cal.timerService && cal.timerService.pomoPhase !== "work")
        ? cal.accentGreen
        : cal.accentPink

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
            pomoRing.requestPaint()
            timerRing.requestPaint()
        }
    }

    onActiveTabChanged: {
        if (activeTab === 1) pomoRing.requestPaint()
        if (activeTab === 2) timerRing.requestPaint()
    }

    Connections {
        target: cal.timerService
        enabled: cal.timerService !== null
        function onPomoProgressChanged() {
            if (cal.open && cal.activeTab === 1) pomoRing.requestPaint()
        }
        function onPomoPhaseChanged() {
            if (cal.open && cal.activeTab === 1) pomoRing.requestPaint()
        }
        function onTimerProgressChanged() {
            if (cal.open && cal.activeTab === 2) timerRing.requestPaint()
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

    function fmtCountdown(sec) {
        if (cal.timerService) return cal.timerService.formatCountdown(sec)
        let s = Math.max(0, Math.floor(sec))
        let m = Math.floor(s / 60)
        let r = s % 60
        return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
    }

    function fmtStopwatch(ms) {
        if (cal.timerService) return cal.timerService.formatStopwatch(ms)
        return "00:00.0"
    }

    function timerPartHours() {
        let sec = cal.timerService ? cal.timerService.timerSetSeconds : 300
        return Math.floor(sec / 3600)
    }

    function timerPartMinutes() {
        let sec = cal.timerService ? cal.timerService.timerSetSeconds : 300
        return Math.floor((sec % 3600) / 60)
    }

    function timerPartSeconds() {
        let sec = cal.timerService ? cal.timerService.timerSetSeconds : 300
        return sec % 60
    }

    function adjustTimerSeconds(deltaSec) {
        if (!cal.timerService) return
        let next = cal.timerService.timerSetSeconds + deltaSec
        if (next < 1) next = 1
        if (next > 86399) next = 86399
        cal.timerService.setTimerDuration(next)
        timerRing.requestPaint()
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

    // Reusable compact stepper row component for Pomo config
    component PomoStepper: RowLayout {
        id: stepper
        property string label: ""
        property int value: 0
        property string suffix: ""
        signal decrement()
        signal increment()

        Layout.fillWidth: true
        spacing: 6

        Text {
            text: stepper.label
            color: cal.textSub
            font.pixelSize: Theme.fontSizeSecondary
            Layout.fillWidth: true
        }

        Rectangle {
            implicitWidth: 22
            implicitHeight: 22
            radius: 6
            color: decArea.containsMouse ? cal.surface1 : cal.surface0
            Text {
                anchors.centerIn: parent
                text: "−"
                color: cal.textMain
                font.pixelSize: Theme.fontSize
            }
            MouseArea {
                id: decArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: stepper.decrement()
            }
        }

        Text {
            text: stepper.value + stepper.suffix
            color: cal.textMain
            font.pixelSize: Theme.fontSizeSecondary
            font.bold: true
            horizontalAlignment: Text.AlignHCenter
            Layout.preferredWidth: 38
        }

        Rectangle {
            implicitWidth: 22
            implicitHeight: 22
            radius: 6
            color: incArea.containsMouse ? cal.surface1 : cal.surface0
            Text {
                anchors.centerIn: parent
                text: "+"
                color: cal.textMain
                font.pixelSize: Theme.fontSize
            }
            MouseArea {
                id: incArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: stepper.increment()
            }
        }
    }

    // Visible Card
    Rectangle {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Theme.barHeight + 6
        anchors.rightMargin: 8

        width: 312
        height: mainCol.implicitHeight + 28
        radius: 12
        color: "#f5181825"
        border.color: cal.surface1
        border.width: 1

        // Absorb clicks inside the card
        MouseArea {
            anchors.fill: parent
        }

        ColumnLayout {
            id: mainCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 10

            // Compact top tab bar
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 30
                radius: 8
                color: "#1e1e2e"
                border.color: cal.surface1
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 3
                    spacing: 3

                    Repeater {
                        model: [
                            { label: "Calendar", idx: 0 },
                            { label: "Pomo", idx: 1 },
                            { label: "Timer", idx: 2 },
                            { label: "Watch", idx: 3 }
                        ]

                        Rectangle {
                            required property var modelData
                            readonly property bool selected: cal.activeTab === modelData.idx
                            readonly property bool tabActive: {
                                if (!cal.timerService) return false
                                if (modelData.idx === 1) return cal.timerService.pomoActive
                                if (modelData.idx === 2) return cal.timerService.timerActive
                                if (modelData.idx === 3) return cal.timerService.stopwatchActive
                                return false
                            }
                            readonly property color dotColor: {
                                if (modelData.idx === 1) return cal.pomoAccent
                                if (modelData.idx === 2) return cal.accentPink
                                return cal.accentBlue
                            }

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 6
                            color: selected ? cal.surface1 : (tabHover.containsMouse ? "#28283a" : "transparent")

                            Row {
                                anchors.centerIn: parent
                                spacing: 4

                                Text {
                                    text: modelData.label
                                    color: selected ? cal.textMain : cal.textSub
                                    font.pixelSize: Theme.fontSizeSecondary
                                    font.bold: selected
                                }

                                Rectangle {
                                    visible: tabActive
                                    width: 5
                                    height: 5
                                    radius: 3
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: dotColor
                                }
                            }

                            MouseArea {
                                id: tabHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: cal.activeTab = modelData.idx
                            }
                        }
                    }
                }
            }

            // ===================== TAB 0: CALENDAR =====================
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10
                visible: cal.activeTab === 0

                // Current time and date (multiline)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    Text {
                        text: Qt.formatDateTime(calClock.date, "hh:mm:ss AP")
                        color: cal.textMain
                        font.pixelSize: Theme.fontSizeDisplay - 6
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                        Layout.fillWidth: true
                    }

                    Text {
                        text: Qt.formatDateTime(calClock.date, "dddd, MMMM d, yyyy")
                        color: cal.textSub
                        font.pixelSize: Theme.fontSizeSecondary
                        horizontalAlignment: Text.AlignHCenter
                        Layout.fillWidth: true
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: cal.surface1
                }

                // Month navigation header
                RowLayout {
                    Layout.fillWidth: true

                    Rectangle {
                        implicitWidth: 26
                        implicitHeight: 26
                        radius: 6
                        color: prevHover.containsMouse ? cal.surface1 : cal.surface0
                        Text {
                            anchors.centerIn: parent
                            text: "‹"
                            color: cal.textMain
                            font.pixelSize: Theme.fontSizeTitle + 2
                        }
                        MouseArea {
                            id: prevHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cal.changeMonth(-1)
                        }
                    }

                    Text {
                        text: Qt.formatDate(new Date(cal.viewYear, cal.viewMonth, 1), "MMMM yyyy")
                        color: cal.textMain
                        font.pixelSize: Theme.fontSizeTitle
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
                        color: nextHover.containsMouse ? cal.surface1 : cal.surface0
                        Text {
                            anchors.centerIn: parent
                            text: "›"
                            color: cal.textMain
                            font.pixelSize: Theme.fontSizeTitle + 2
                        }
                        MouseArea {
                            id: nextHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cal.changeMonth(1)
                        }
                    }
                }

                // Weekday labels & day grid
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
                            color: cal.accentBlue
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            Layout.fillWidth: true
                        }
                    }

                    Repeater {
                        model: cal.daysModel
                        Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 28
                            radius: 6
                            color: modelData.isToday ? cal.accentBlue : "transparent"

                            Text {
                                anchors.centerIn: parent
                                text: modelData.day
                                color: modelData.isToday
                                    ? cal.textOnAccent
                                    : (modelData.inMonth ? cal.textMain : "#45475a")
                                font.pixelSize: Theme.fontSize
                                font.bold: modelData.isToday
                            }
                        }
                    }
                }
            }

            // ===================== TAB 1: POMODORO =====================
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10
                visible: cal.activeTab === 1

                // Phase badge & cycle dots
                RowLayout {
                    Layout.fillWidth: true

                    Rectangle {
                        implicitHeight: 22
                        implicitWidth: phaseText.implicitWidth + 16
                        radius: 11
                        color: Qt.rgba(cal.pomoAccent.r, cal.pomoAccent.g, cal.pomoAccent.b, 0.16)
                        border.color: cal.pomoAccent
                        border.width: 1

                        Text {
                            id: phaseText
                            anchors.centerIn: parent
                            text: cal.timerService
                                ? cal.timerService.pomoPhaseLabel(cal.timerService.pomoPhase)
                                : "Focus"
                            color: cal.pomoAccent
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Row {
                        spacing: 5
                        Repeater {
                            model: cal.timerService ? cal.timerService.pomoCyclesBeforeLong : 4
                            Rectangle {
                                required property int index
                                readonly property int currentCycle: cal.timerService ? cal.timerService.pomoCycle : 1
                                width: 8
                                height: 8
                                radius: 4
                                color: (index + 1) <= currentCycle ? cal.pomoAccent : cal.surface1
                            }
                        }
                    }
                }

                // Circular countdown ring
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 132
                    implicitHeight: 132

                    Canvas {
                        id: pomoRing
                        anchors.fill: parent
                        antialiasing: true
                        onPaint: {
                            let ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            let cx = width / 2
                            let cy = height / 2
                            let r = Math.min(cx, cy) - 7
                            let prog = cal.timerService ? cal.timerService.pomoProgress : 1.0

                            // Background track
                            ctx.beginPath()
                            ctx.arc(cx, cy, r, 0, Math.PI * 2, false)
                            ctx.strokeStyle = "#313244"
                            ctx.lineWidth = 6
                            ctx.stroke()

                            // Remaining arc
                            if (prog > 0) {
                                let start = -Math.PI / 2
                                let end = start - prog * Math.PI * 2
                                ctx.beginPath()
                                ctx.arc(cx, cy, r, start, end, true)
                                ctx.strokeStyle = cal.pomoAccent.toString()
                                ctx.lineWidth = 6
                                ctx.lineCap = "round"
                                ctx.stroke()
                            }
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        spacing: 2

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: cal.fmtCountdown(cal.timerService ? cal.timerService.pomoRemainingSec : 1500)
                            color: cal.textMain
                            font.pixelSize: Theme.fontSizeDisplay
                            font.bold: true
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: cal.timerService && cal.timerService.pomoRunning
                                ? "Running"
                                : (cal.timerService && cal.timerService.pomoActive ? "Paused" : "Ready")
                            color: cal.textMuted
                            font.pixelSize: Theme.fontSizeSmall
                        }
                    }
                }

                // Controls
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        radius: 8
                        color: cal.pomoAccent

                        Text {
                            anchors.centerIn: parent
                            text: (cal.timerService && cal.timerService.pomoRunning) ? "Pause" : "Start"
                            color: cal.textOnAccent
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!cal.timerService) return
                                if (cal.timerService.pomoRunning) {
                                    cal.timerService.pausePomo()
                                } else {
                                    cal.timerService.startPomo()
                                }
                            }
                        }
                    }

                    Rectangle {
                        implicitWidth: 58
                        implicitHeight: 30
                        radius: 8
                        color: skipHover.containsMouse ? cal.surface1 : cal.surface0

                        Text {
                            anchors.centerIn: parent
                            text: "Skip"
                            color: cal.textMain
                            font.pixelSize: Theme.fontSize
                        }

                        MouseArea {
                            id: skipHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (cal.timerService) {
                                    cal.timerService.skipPomoPhase()
                                    pomoRing.requestPaint()
                                }
                            }
                        }
                    }

                    Rectangle {
                        implicitWidth: 58
                        implicitHeight: 30
                        radius: 8
                        color: pResetHover.containsMouse ? cal.surface1 : cal.surface0

                        Text {
                            anchors.centerIn: parent
                            text: "Reset"
                            color: cal.textMain
                            font.pixelSize: Theme.fontSize
                        }

                        MouseArea {
                            id: pResetHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (cal.timerService) {
                                    cal.timerService.resetPomo()
                                    pomoRing.requestPaint()
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: cal.surface1
                }

                // Inline config steppers
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    PomoStepper {
                        label: "Work"
                        value: cal.timerService ? cal.timerService.pomoWorkMinutes : 25
                        suffix: "m"
                        onDecrement: if (cal.timerService) cal.timerService.setPomoConfig(
                            cal.timerService.pomoWorkMinutes - 1,
                            cal.timerService.pomoShortBreakMinutes,
                            cal.timerService.pomoLongBreakMinutes,
                            cal.timerService.pomoCyclesBeforeLong
                        )
                        onIncrement: if (cal.timerService) cal.timerService.setPomoConfig(
                            cal.timerService.pomoWorkMinutes + 1,
                            cal.timerService.pomoShortBreakMinutes,
                            cal.timerService.pomoLongBreakMinutes,
                            cal.timerService.pomoCyclesBeforeLong
                        )
                    }

                    PomoStepper {
                        label: "Short Break"
                        value: cal.timerService ? cal.timerService.pomoShortBreakMinutes : 5
                        suffix: "m"
                        onDecrement: if (cal.timerService) cal.timerService.setPomoConfig(
                            cal.timerService.pomoWorkMinutes,
                            cal.timerService.pomoShortBreakMinutes - 1,
                            cal.timerService.pomoLongBreakMinutes,
                            cal.timerService.pomoCyclesBeforeLong
                        )
                        onIncrement: if (cal.timerService) cal.timerService.setPomoConfig(
                            cal.timerService.pomoWorkMinutes,
                            cal.timerService.pomoShortBreakMinutes + 1,
                            cal.timerService.pomoLongBreakMinutes,
                            cal.timerService.pomoCyclesBeforeLong
                        )
                    }

                    PomoStepper {
                        label: "Long Break"
                        value: cal.timerService ? cal.timerService.pomoLongBreakMinutes : 15
                        suffix: "m"
                        onDecrement: if (cal.timerService) cal.timerService.setPomoConfig(
                            cal.timerService.pomoWorkMinutes,
                            cal.timerService.pomoShortBreakMinutes,
                            cal.timerService.pomoLongBreakMinutes - 1,
                            cal.timerService.pomoCyclesBeforeLong
                        )
                        onIncrement: if (cal.timerService) cal.timerService.setPomoConfig(
                            cal.timerService.pomoWorkMinutes,
                            cal.timerService.pomoShortBreakMinutes,
                            cal.timerService.pomoLongBreakMinutes + 1,
                            cal.timerService.pomoCyclesBeforeLong
                        )
                    }

                    PomoStepper {
                        label: "Cycles"
                        value: cal.timerService ? cal.timerService.pomoCyclesBeforeLong : 4
                        suffix: ""
                        onDecrement: if (cal.timerService) cal.timerService.setPomoConfig(
                            cal.timerService.pomoWorkMinutes,
                            cal.timerService.pomoShortBreakMinutes,
                            cal.timerService.pomoLongBreakMinutes,
                            cal.timerService.pomoCyclesBeforeLong - 1
                        )
                        onIncrement: if (cal.timerService) cal.timerService.setPomoConfig(
                            cal.timerService.pomoWorkMinutes,
                            cal.timerService.pomoShortBreakMinutes,
                            cal.timerService.pomoLongBreakMinutes,
                            cal.timerService.pomoCyclesBeforeLong + 1
                        )
                    }
                }
            }

            // ===================== TAB 2: TIMER =====================
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10
                visible: cal.activeTab === 2

                // Circular countdown ring
                Item {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 132
                    implicitHeight: 132

                    Canvas {
                        id: timerRing
                        anchors.fill: parent
                        antialiasing: true
                        onPaint: {
                            let ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            let cx = width / 2
                            let cy = height / 2
                            let r = Math.min(cx, cy) - 7
                            let prog = cal.timerService ? cal.timerService.timerProgress : 1.0

                            ctx.beginPath()
                            ctx.arc(cx, cy, r, 0, Math.PI * 2, false)
                            ctx.strokeStyle = "#313244"
                            ctx.lineWidth = 6
                            ctx.stroke()

                            if (prog > 0) {
                                let start = -Math.PI / 2
                                let end = start - prog * Math.PI * 2
                                ctx.beginPath()
                                ctx.arc(cx, cy, r, start, end, true)
                                ctx.strokeStyle = cal.accentPink.toString()
                                ctx.lineWidth = 6
                                ctx.lineCap = "round"
                                ctx.stroke()
                            }
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        spacing: 2

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: cal.fmtCountdown(cal.timerService ? cal.timerService.timerRemainingSec : 300)
                            color: cal.textMain
                            font.pixelSize: Theme.fontSizeDisplay - 2
                            font.bold: true
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: cal.timerService && cal.timerService.timerRunning
                                ? "Running"
                                : (cal.timerService && cal.timerService.timerActive ? "Paused" : "Ready")
                            color: cal.textMuted
                            font.pixelSize: Theme.fontSizeSmall
                        }
                    }
                }

                // Quick preset pills
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    Repeater {
                        model: [
                            { label: "1m", sec: 60 },
                            { label: "5m", sec: 300 },
                            { label: "10m", sec: 600 },
                            { label: "15m", sec: 900 },
                            { label: "30m", sec: 1800 }
                        ]

                        Rectangle {
                            required property var modelData
                            readonly property bool isSelected: cal.timerService
                                && !cal.timerService.timerActive
                                && cal.timerService.timerSetSeconds === modelData.sec

                            Layout.fillWidth: true
                            implicitHeight: 24
                            radius: 12
                            color: isSelected
                                ? Qt.rgba(cal.accentPink.r, cal.accentPink.g, cal.accentPink.b, 0.22)
                                : (presetHover.containsMouse ? cal.surface1 : cal.surface0)
                            border.color: isSelected ? cal.accentPink : "transparent"
                            border.width: 1

                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                color: isSelected ? cal.accentPink : cal.textSub
                                font.pixelSize: Theme.fontSizeSecondary
                                font.bold: isSelected
                            }

                            MouseArea {
                                id: presetHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!cal.timerService) return
                                    cal.timerService.setTimerDuration(modelData.sec)
                                    timerRing.requestPaint()
                                }
                            }
                        }
                    }
                }

                // Custom H / M / S steppers
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Repeater {
                        model: [
                            { label: "H", step: 3600 },
                            { label: "M", step: 60 },
                            { label: "S", step: 1 }
                        ]

                        ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 3

                            Text {
                                text: modelData.label
                                color: cal.textMuted
                                font.pixelSize: Theme.fontSizeSmall
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                Layout.fillWidth: true
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Rectangle {
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: 6
                                    color: tDecHover.containsMouse ? cal.surface1 : cal.surface0
                                    Text {
                                        anchors.centerIn: parent
                                        text: "−"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: tDecHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.adjustTimerSeconds(-modelData.step)
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    color: cal.textMain
                                    font.pixelSize: Theme.fontSize
                                    font.bold: true
                                    text: {
                                        let v = modelData.label === "H"
                                            ? cal.timerPartHours()
                                            : (modelData.label === "M" ? cal.timerPartMinutes() : cal.timerPartSeconds())
                                        return v < 10 ? "0" + v : String(v)
                                    }
                                }

                                Rectangle {
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: 6
                                    color: tIncHover.containsMouse ? cal.surface1 : cal.surface0
                                    Text {
                                        anchors.centerIn: parent
                                        text: "+"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: tIncHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.adjustTimerSeconds(modelData.step)
                                    }
                                }
                            }
                        }
                    }
                }

                // Controls
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        radius: 8
                        color: cal.accentPink

                        Text {
                            anchors.centerIn: parent
                            text: (cal.timerService && cal.timerService.timerRunning) ? "Pause" : "Start"
                            color: cal.textOnAccent
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!cal.timerService) return
                                if (cal.timerService.timerRunning) {
                                    cal.timerService.pauseTimer()
                                } else {
                                    cal.timerService.startTimer()
                                }
                            }
                        }
                    }

                    Rectangle {
                        implicitWidth: 72
                        implicitHeight: 30
                        radius: 8
                        color: tResetHover.containsMouse ? cal.surface1 : cal.surface0

                        Text {
                            anchors.centerIn: parent
                            text: "Reset"
                            color: cal.textMain
                            font.pixelSize: Theme.fontSize
                        }

                        MouseArea {
                            id: tResetHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (cal.timerService) {
                                    cal.timerService.resetTimer()
                                    timerRing.requestPaint()
                                }
                            }
                        }
                    }
                }
            }

            // ===================== TAB 3: STOPWATCH =====================
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 10
                visible: cal.activeTab === 3

                // Big readout
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 74
                    radius: 10
                    color: "#1e1e2e"
                    border.color: (cal.timerService && cal.timerService.stopwatchRunning)
                        ? cal.accentBlue
                        : cal.surface1
                    border.width: 1

                    Column {
                        anchors.centerIn: parent
                        spacing: 2

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: cal.fmtStopwatch(cal.timerService ? cal.timerService.stopwatchElapsedMs : 0)
                            color: cal.textMain
                            font.pixelSize: Theme.fontSizeDisplay + 2
                            font.bold: true
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: cal.timerService && cal.timerService.stopwatchRunning
                                ? "Running"
                                : (cal.timerService && cal.timerService.stopwatchActive ? "Paused" : "Ready")
                            color: cal.textMuted
                            font.pixelSize: Theme.fontSizeSmall
                        }
                    }
                }

                // Controls
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        radius: 8
                        color: cal.accentBlue

                        Text {
                            anchors.centerIn: parent
                            text: (cal.timerService && cal.timerService.stopwatchRunning) ? "Pause" : "Start"
                            color: cal.textOnAccent
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (!cal.timerService) return
                                if (cal.timerService.stopwatchRunning) {
                                    cal.timerService.pauseStopwatch()
                                } else {
                                    cal.timerService.startStopwatch()
                                }
                            }
                        }
                    }

                    Rectangle {
                        implicitWidth: 58
                        implicitHeight: 30
                        radius: 8
                        opacity: (cal.timerService && cal.timerService.stopwatchActive) ? 1.0 : 0.45
                        color: lapHover.containsMouse ? cal.surface1 : cal.surface0

                        Text {
                            anchors.centerIn: parent
                            text: "Lap"
                            color: cal.textMain
                            font.pixelSize: Theme.fontSize
                        }

                        MouseArea {
                            id: lapHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            enabled: cal.timerService !== null && cal.timerService.stopwatchActive
                            onClicked: cal.timerService.lapStopwatch()
                        }
                    }

                    Rectangle {
                        implicitWidth: 58
                        implicitHeight: 30
                        radius: 8
                        color: swResetHover.containsMouse ? cal.surface1 : cal.surface0

                        Text {
                            anchors.centerIn: parent
                            text: "Reset"
                            color: cal.textMain
                            font.pixelSize: Theme.fontSize
                        }

                        MouseArea {
                            id: swResetHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (cal.timerService) cal.timerService.resetStopwatch()
                            }
                        }
                    }
                }

                // Scrollable lap list
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: (cal.timerService && cal.timerService.stopwatchLaps.length > 0) ? 130 : 40
                    radius: 8
                    color: "#1e1e2e"
                    border.color: cal.surface1
                    border.width: 1
                    clip: true

                    Text {
                        anchors.centerIn: parent
                        visible: !cal.timerService || cal.timerService.stopwatchLaps.length === 0
                        text: "No laps recorded"
                        color: cal.textMuted
                        font.pixelSize: Theme.fontSizeSecondary
                    }

                    ListView {
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 4
                        clip: true
                        visible: cal.timerService !== null && cal.timerService.stopwatchLaps.length > 0
                        model: cal.timerService ? cal.timerService.stopwatchLaps : []

                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width
                            height: 24
                            radius: 6
                            color: cal.surface0

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8

                                Text {
                                    text: "#" + modelData.index
                                    color: cal.accentBlue
                                    font.pixelSize: Theme.fontSizeSecondary
                                    font.bold: true
                                    Layout.preferredWidth: 32
                                }

                                Text {
                                    text: "+" + modelData.lapText
                                    color: cal.textSub
                                    font.pixelSize: Theme.fontSizeSecondary
                                    Layout.fillWidth: true
                                }

                                Text {
                                    text: modelData.totalText
                                    color: cal.textMain
                                    font.pixelSize: Theme.fontSizeSecondary
                                    font.bold: true
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
