import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: cal

    property bool open: false
    property var timerService: null
    property int activeTab: 0 // 0=Calendar, 1=Pomo, 2=Timer, 3=Watch
    property string timerMode: "duration" // "duration" | "until"
    property int untilHour12: 9
    property int untilMinute: 0
    property bool untilIsPm: true
    property string untilErrorText: ""
    readonly property int untilHour24: {
        if (untilIsPm) return untilHour12 === 12 ? 12 : untilHour12 + 12
        return untilHour12 === 12 ? 0 : untilHour12
    }

    property var currentDate: new Date()
    property int viewYear: currentDate.getFullYear()
    property int viewMonth: currentDate.getMonth() // 0-11

    signal closeRequested()

    visible: open
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: (cal.open && cal.activeTab === 2 && cal.timerMode === "until")
        ? WlrKeyboardFocus.OnDemand
        : WlrKeyboardFocus.None

    readonly property color accentPink: "#f38ba8"
    readonly property color accentPeach: "#fab387"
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

    Component.onCompleted: {
        cal.initUntilDefault()
    }

    onOpenChanged: {
        if (open) {
            let now = new Date()
            currentDate = now
            viewYear = now.getFullYear()
            viewMonth = now.getMonth()
            cal.untilErrorText = ""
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

    function pad2(n) {
        return (n < 10 ? "0" : "") + n
    }

    function initUntilDefault() {
        let next = new Date()
        next.setHours(next.getHours() + 1, 0, 0, 0)
        let h24 = next.getHours()
        cal.untilIsPm = h24 >= 12
        let h12 = h24 % 12
        cal.untilHour12 = h12 === 0 ? 12 : h12
        cal.untilMinute = 0
    }

    function setUntilFrom24(hour24, minute) {
        let h = ((hour24 % 24) + 24) % 24
        let m = Math.max(0, Math.min(59, minute))
        cal.untilIsPm = h >= 12
        let h12 = h % 12
        cal.untilHour12 = h12 === 0 ? 12 : h12
        cal.untilMinute = m
    }

    function formatDurationShort(sec) {
        let s = Math.max(0, Math.round(sec))
        if (s < 60) return s + "s"
        let totalMin = Math.round(s / 60)
        if (totalMin === 0) return "<1m"
        let h = Math.floor(totalMin / 60)
        let m = totalMin % 60
        if (h > 0 && m > 0) return h + "h " + m + "m"
        if (h > 0) return h + "h"
        return m + "m"
    }

    function untilTargetPreview(nowDate, hour24, minute) {
        let now = nowDate ? nowDate : new Date()
        let target = new Date(now.getFullYear(), now.getMonth(), now.getDate(), hour24, minute, 0, 0)
        let isTomorrow = false
        if (target.getTime() <= now.getTime()) {
            target.setDate(target.getDate() + 1)
            isTomorrow = true
        }
        let diffSec = (cal.timerService && typeof cal.timerService.computeUntilSeconds === "function")
            ? cal.timerService.computeUntilSeconds(hour24, minute)
            : Math.max(1, Math.min(86400, Math.round((target.getTime() - now.getTime()) / 1000)))
        let h12 = hour24 % 12
        if (h12 === 0) h12 = 12
        let ap = hour24 >= 12 ? "PM" : "AM"
        let label = h12 + ":" + cal.pad2(minute) + " " + ap + (isTomorrow ? " (tomorrow)" : "")
        return "Ends at " + label + " · in " + cal.formatDurationShort(diffSec)
    }

    function applyUntilSelection(shouldStart) {
        cal.untilErrorText = ""
        if (!cal.timerService) return
        if (shouldStart) {
            cal.timerService.startTimerUntil(cal.untilHour24, cal.untilMinute)
        } else if (!cal.timerService.timerActive) {
            cal.timerService.setTimerUntil(cal.untilHour24, cal.untilMinute)
        }
        timerRing.requestPaint()
    }

    function adjustUntilHour(delta) {
        let h = cal.untilHour24 + delta
        h = ((h % 24) + 24) % 24
        cal.setUntilFrom24(h, cal.untilMinute)
        cal.applyUntilSelection(false)
    }

    function adjustUntilMinute(delta) {
        let total = cal.untilHour24 * 60 + cal.untilMinute + delta
        total = ((total % 1440) + 1440) % 1440
        cal.setUntilFrom24(Math.floor(total / 60), total % 60)
        cal.applyUntilSelection(false)
    }

    function toggleUntilAmPm() {
        cal.untilIsPm = !cal.untilIsPm
        cal.applyUntilSelection(false)
    }

    function parseTimeString(raw) {
        if (!raw) return null
        let s = String(raw).trim().toLowerCase().replace(/\./g, "")
        if (s.length === 0) return null

        let m = s.match(/^(\d{1,2})(?::(\d{1,2}))?\s*(am|pm|a|p)?$/)
        let hour = -1
        let minute = 0
        let suffix = ""
        if (m) {
            hour = parseInt(m[1], 10)
            minute = m[2] !== undefined ? parseInt(m[2], 10) : 0
            suffix = m[3] || ""
        } else {
            let mCompact = s.match(/^(\d{1,2})(\d{2})\s*(am|pm|a|p)?$/)
            if (!mCompact) return null
            hour = parseInt(mCompact[1], 10)
            minute = parseInt(mCompact[2], 10)
            suffix = mCompact[3] || ""
        }

        if (isNaN(hour) || isNaN(minute) || minute < 0 || minute > 59) return null

        let isAm = suffix === "am" || suffix === "a"
        let isPm = suffix === "pm" || suffix === "p"
        if (isAm || isPm) {
            if (hour < 1 || hour > 12) return null
            if (isPm) hour = (hour === 12 ? 12 : hour + 12)
            else hour = (hour === 12 ? 0 : hour)
        } else {
            if (hour < 0 || hour > 23) return null
        }

        return { hour24: hour, minute: minute }
    }

    function submitUntilQuickInput(textValue) {
        let parsed = cal.parseTimeString(textValue)
        if (!parsed) {
            cal.untilErrorText = "Try 9pm, 9:00 PM, 11:29am, or 21:00"
            return false
        }
        cal.setUntilFrom24(parsed.hour24, parsed.minute)
        cal.applyUntilSelection(false)
        return true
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

            // Prominent in-popup alarm banner (visible on any tab)
            Rectangle {
                id: alarmBanner
                Layout.fillWidth: true
                visible: cal.timerService !== null && cal.timerService.alarmRinging
                implicitHeight: alarmCol.implicitHeight + 16
                radius: 10
                color: Qt.rgba(cal.accentPink.r, cal.accentPink.g, cal.accentPink.b, 0.14)
                border.color: cal.accentPink
                border.width: 1

                SequentialAnimation on border.color {
                    running: alarmBanner.visible && cal.open
                    loops: Animation.Infinite
                    ColorAnimation { to: cal.accentPeach; duration: 600; easing.type: Easing.InOutSine }
                    ColorAnimation { to: cal.accentPink; duration: 600; easing.type: Easing.InOutSine }
                }

                ColumnLayout {
                    id: alarmCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 8
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: cal.accentPink
                            SequentialAnimation on opacity {
                                running: alarmBanner.visible && cal.open
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.3; duration: 500; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1.0; duration: 500; easing.type: Easing.InOutSine }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: (cal.timerService && cal.timerService.alarmTitle)
                                ? cal.timerService.alarmTitle
                                : "Alarm"
                            color: cal.textMain
                            font.pixelSize: Theme.fontSize
                            font.bold: true
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            visible: cal.timerService !== null && cal.timerService.alarmSnoozeCount > 0
                            implicitHeight: 16
                            implicitWidth: snoozeBadgeText.implicitWidth + 10
                            radius: 8
                            color: Qt.rgba(cal.accentPeach.r, cal.accentPeach.g, cal.accentPeach.b, 0.22)
                            border.color: cal.accentPeach
                            border.width: 1

                            Text {
                                id: snoozeBadgeText
                                anchors.centerIn: parent
                                text: cal.timerService ? ("Snoozed ×" + cal.timerService.alarmSnoozeCount) : ""
                                color: cal.accentPeach
                                font.pixelSize: Theme.fontSizeSmall
                                font.bold: true
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: cal.timerService !== null && cal.timerService.alarmBody.length > 0
                        text: cal.timerService ? cal.timerService.alarmBody : ""
                        color: cal.textSub
                        font.pixelSize: Theme.fontSizeSecondary
                        wrapMode: Text.Wrap
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Repeater {
                            model: [
                                { label: "+1m", mins: 1, accent: false },
                                { label: "+5m", mins: 5, accent: true },
                                { label: "+10m", mins: 10, accent: false }
                            ]

                            Rectangle {
                                required property var modelData
                                Layout.preferredWidth: 44
                                implicitHeight: 24
                                radius: 6
                                color: modelData.accent
                                    ? Qt.rgba(cal.accentPeach.r, cal.accentPeach.g, cal.accentPeach.b, snzHover.containsMouse ? 0.32 : 0.2)
                                    : (snzHover.containsMouse ? cal.surface1 : cal.surface0)
                                border.color: modelData.accent ? cal.accentPeach : "transparent"
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: modelData.accent ? cal.accentPeach : cal.textMain
                                    font.pixelSize: Theme.fontSizeSecondary
                                    font.bold: modelData.accent
                                }

                                MouseArea {
                                    id: snzHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (cal.timerService) {
                                            cal.timerService.snoozeAlarm(modelData.mins)
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 24
                            radius: 6
                            color: dismissHover.containsMouse ? "#f5a0b8" : cal.accentPink

                            Text {
                                anchors.centerIn: parent
                                text: "Dismiss"
                                color: cal.textOnAccent
                                font.pixelSize: Theme.fontSizeSecondary
                                font.bold: true
                            }

                            MouseArea {
                                id: dismissHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (cal.timerService) {
                                        cal.timerService.dismissAlarm()
                                    }
                                }
                            }
                        }
                    }
                }
            }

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

                // Badge shown while a timer-until target is active
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    visible: cal.timerService !== null
                        && cal.timerService.timerUntilActive
                        && cal.timerService.timerTargetText.length > 0
                    implicitHeight: 20
                    implicitWidth: untilBadgeText.implicitWidth + 14
                    radius: 10
                    color: Qt.rgba(cal.accentPink.r, cal.accentPink.g, cal.accentPink.b, 0.16)
                    border.color: cal.accentPink
                    border.width: 1

                    Text {
                        id: untilBadgeText
                        anchors.centerIn: parent
                        text: cal.timerService ? ("Until " + cal.timerService.timerTargetText) : ""
                        color: cal.accentPink
                        font.pixelSize: Theme.fontSizeSmall
                        font.bold: true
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
                                    cal.timerMode = "duration"
                                    cal.untilErrorText = ""
                                    cal.timerService.setTimerDuration(modelData.sec)
                                    timerRing.requestPaint()
                                }
                            }
                        }
                    }
                }

                // Duration | Until mode toggle (when not active)
                Rectangle {
                    Layout.fillWidth: true
                    visible: !cal.timerService || !cal.timerService.timerActive
                    implicitHeight: 26
                    radius: 7
                    color: "#1e1e2e"
                    border.color: cal.surface1
                    border.width: 1

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 2
                        spacing: 2

                        Repeater {
                            model: [
                                { label: "Duration", mode: "duration" },
                                { label: "Until", mode: "until" }
                            ]

                            Rectangle {
                                required property var modelData
                                readonly property bool selected: cal.timerMode === modelData.mode

                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                radius: 5
                                color: selected ? cal.surface1 : (modeHover.containsMouse ? "#28283a" : "transparent")

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: selected ? cal.textMain : cal.textSub
                                    font.pixelSize: Theme.fontSizeSecondary
                                    font.bold: selected
                                }

                                MouseArea {
                                    id: modeHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        cal.timerMode = modelData.mode
                                        cal.untilErrorText = ""
                                        if (modelData.mode === "until") {
                                            cal.applyUntilSelection(false)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Custom H / M / S steppers (Duration mode)
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    visible: cal.timerMode === "duration" || (cal.timerService !== null && cal.timerService.timerActive)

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

                // Wall-clock "Timer until" picker (Until mode, when not active)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    visible: cal.timerMode === "until" && (!cal.timerService || !cal.timerService.timerActive)

                    // Hour / Minute / AM-PM steppers (click + wheel)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        // Hour stepper
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                text: "Hour"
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
                                    color: uHDecHover.containsMouse ? cal.surface1 : cal.surface0
                                    Text {
                                        anchors.centerIn: parent
                                        text: "−"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: uHDecHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.adjustUntilHour(-1)
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 22
                                    radius: 6
                                    color: "transparent"

                                    Text {
                                        anchors.centerIn: parent
                                        text: cal.pad2(cal.untilHour12)
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSize
                                        font.bold: true
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.SizeVerCursor
                                        onWheel: (wheel) => {
                                            if (wheel.angleDelta.y > 0) cal.adjustUntilHour(1)
                                            else if (wheel.angleDelta.y < 0) cal.adjustUntilHour(-1)
                                        }
                                    }
                                }

                                Rectangle {
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: 6
                                    color: uHIncHover.containsMouse ? cal.surface1 : cal.surface0
                                    Text {
                                        anchors.centerIn: parent
                                        text: "+"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: uHIncHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.adjustUntilHour(1)
                                    }
                                }
                            }
                        }

                        // Minute stepper
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Text {
                                text: "Min"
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
                                    color: uMDecHover.containsMouse ? cal.surface1 : cal.surface0
                                    Text {
                                        anchors.centerIn: parent
                                        text: "−"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: uMDecHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.adjustUntilMinute(-1)
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 22
                                    radius: 6
                                    color: "transparent"

                                    Text {
                                        anchors.centerIn: parent
                                        text: cal.pad2(cal.untilMinute)
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSize
                                        font.bold: true
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.SizeVerCursor
                                        onWheel: (wheel) => {
                                            if (wheel.angleDelta.y > 0) cal.adjustUntilMinute(1)
                                            else if (wheel.angleDelta.y < 0) cal.adjustUntilMinute(-1)
                                        }
                                    }
                                }

                                Rectangle {
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: 6
                                    color: uMIncHover.containsMouse ? cal.surface1 : cal.surface0
                                    Text {
                                        anchors.centerIn: parent
                                        text: "+"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: uMIncHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.adjustUntilMinute(1)
                                    }
                                }
                            }
                        }

                        // AM/PM toggle
                        ColumnLayout {
                            spacing: 2

                            Text {
                                text: "AM/PM"
                                color: cal.textMuted
                                font.pixelSize: Theme.fontSizeSmall
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                Layout.fillWidth: true
                            }

                            Rectangle {
                                implicitWidth: 46
                                implicitHeight: 22
                                radius: 6
                                color: amPmHover.containsMouse ? cal.surface1 : cal.surface0
                                border.color: cal.surface1
                                border.width: 1

                                Text {
                                    anchors.centerIn: parent
                                    text: cal.untilIsPm ? "PM" : "AM"
                                    color: cal.accentPink
                                    font.pixelSize: Theme.fontSizeSecondary
                                    font.bold: true
                                }

                                MouseArea {
                                    id: amPmHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: cal.toggleUntilAmPm()
                                    onWheel: (wheel) => {
                                        if (wheel.angleDelta.y !== 0) cal.toggleUntilAmPm()
                                    }
                                }
                            }
                        }
                    }

                    // Quick text entry
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 26
                            radius: 6
                            color: "#1e1e2e"
                            border.color: cal.untilErrorText.length > 0
                                ? cal.accentPink
                                : (untilQuickInput.activeFocus ? cal.accentBlue : cal.surface1)
                            border.width: 1

                            Text {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                text: "Type e.g. 9:00 PM, 11:29am, 21:00"
                                color: cal.textMuted
                                font.pixelSize: Theme.fontSizeSecondary
                                elide: Text.ElideRight
                                visible: untilQuickInput.text.length === 0 && !untilQuickInput.activeFocus
                            }

                            TextInput {
                                id: untilQuickInput
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                verticalAlignment: Text.AlignVCenter
                                color: cal.textMain
                                selectionColor: cal.accentBlue
                                selectedTextColor: cal.textOnAccent
                                font.pixelSize: Theme.fontSizeSecondary
                                clip: true
                                onTextChanged: {
                                    if (cal.untilErrorText.length > 0) cal.untilErrorText = ""
                                }
                                onAccepted: {
                                    if (cal.submitUntilQuickInput(text)) {
                                        text = ""
                                        focus = false
                                    }
                                }
                            }
                        }

                        Rectangle {
                            implicitWidth: 40
                            implicitHeight: 26
                            radius: 6
                            color: setTimeHover.containsMouse ? cal.surface1 : cal.surface0

                            Text {
                                anchors.centerIn: parent
                                text: "Set"
                                color: cal.textMain
                                font.pixelSize: Theme.fontSizeSecondary
                                font.bold: true
                            }

                            MouseArea {
                                id: setTimeHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (untilQuickInput.text.trim().length > 0) {
                                        if (cal.submitUntilQuickInput(untilQuickInput.text)) {
                                            untilQuickInput.text = ""
                                            untilQuickInput.focus = false
                                        }
                                    } else {
                                        cal.applyUntilSelection(false)
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        visible: cal.untilErrorText.length > 0
                        text: cal.untilErrorText
                        color: cal.accentPink
                        font.pixelSize: Theme.fontSizeSmall
                        horizontalAlignment: Text.AlignHCenter
                    }

                    Text {
                        Layout.fillWidth: true
                        text: cal.untilTargetPreview(calClock.date, cal.untilHour24, cal.untilMinute)
                        color: cal.accentPink
                        font.pixelSize: Theme.fontSizeSecondary
                        horizontalAlignment: Text.AlignHCenter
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
                                } else if (!cal.timerService.timerActive && cal.timerMode === "until") {
                                    cal.timerService.startTimerUntil(cal.untilHour24, cal.untilMinute)
                                    timerRing.requestPaint()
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
