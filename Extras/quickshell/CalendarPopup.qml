import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: cal

    property bool open: false
    property var timerService: null
    property int activeTab: 0 // 0=Calendar, 1=Pomo, 2=Timer, 3=Watch, 4=Alarm
    property string timerMode: "duration" // "duration" | "until"
    property int untilHour12: 9
    property int untilMinute: 0
    property bool untilIsPm: true
    property string untilErrorText: ""
    readonly property int untilHour24: {
        if (untilIsPm) return untilHour12 === 12 ? 12 : untilHour12 + 12
        return untilHour12 === 12 ? 0 : untilHour12
    }

    // Alarm editor state (Tab 4)
    property bool alarmEditorOpen: false
    property string alarmEditingId: ""
    property string alarmDraftLabel: ""
    property int alarmDraftHour12: 7
    property int alarmDraftMinute: 0
    property bool alarmDraftIsPm: false
    property var alarmDraftDays: []
    property string alarmDraftError: ""
    readonly property int alarmDraftHour24: {
        if (alarmDraftIsPm) return alarmDraftHour12 === 12 ? 12 : alarmDraftHour12 + 12
        return alarmDraftHour12 === 12 ? 0 : alarmDraftHour12
    }

    // World clock picker state (Tab 5)
    property bool worldPickerOpen: false
    property bool worldCustomMode: false
    property string worldSearchText: ""
    property string worldCustomLabel: ""
    property real worldCustomGmt: 0
    property string worldCustomGmtText: "0"
    property string worldCustomError: ""
    readonly property var curatedTimeZones: [
        { label: "UTC", zone: "Etc/UTC" },
        { label: "Dhaka", zone: "Asia/Dhaka" },
        { label: "London", zone: "Europe/London" },
        { label: "Paris", zone: "Europe/Paris" },
        { label: "Berlin", zone: "Europe/Berlin" },
        { label: "Amsterdam", zone: "Europe/Amsterdam" },
        { label: "Madrid", zone: "Europe/Madrid" },
        { label: "Rome", zone: "Europe/Rome" },
        { label: "Cairo", zone: "Africa/Cairo" },
        { label: "Istanbul", zone: "Europe/Istanbul" },
        { label: "Dubai", zone: "Asia/Dubai" },
        { label: "Karachi", zone: "Asia/Karachi" },
        { label: "Mumbai", zone: "Asia/Kolkata" },
        { label: "Bangkok", zone: "Asia/Bangkok" },
        { label: "Singapore", zone: "Asia/Singapore" },
        { label: "Hong Kong", zone: "Asia/Hong_Kong" },
        { label: "Shanghai", zone: "Asia/Shanghai" },
        { label: "Tokyo", zone: "Asia/Tokyo" },
        { label: "Seoul", zone: "Asia/Seoul" },
        { label: "Sydney", zone: "Australia/Sydney" },
        { label: "Auckland", zone: "Pacific/Auckland" },
        { label: "Honolulu", zone: "Pacific/Honolulu" },
        { label: "Anchorage", zone: "America/Anchorage" },
        { label: "Los Angeles", zone: "America/Los_Angeles" },
        { label: "Denver", zone: "America/Denver" },
        { label: "Chicago", zone: "America/Chicago" },
        { label: "New York", zone: "America/New_York" },
        { label: "Toronto", zone: "America/Toronto" },
        { label: "Mexico City", zone: "America/Mexico_City" },
        { label: "São Paulo", zone: "America/Sao_Paulo" }
    ]

    property var currentDate: new Date()
    property int viewYear: currentDate.getFullYear()
    property int viewMonth: currentDate.getMonth() // 0-11

    signal closeRequested()

    visible: open
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: (cal.open && (
        (cal.activeTab === 0 && cal.worldPickerOpen)
        || (cal.activeTab === 2 && cal.timerMode === "until")
        || (cal.activeTab === 4 && cal.alarmEditorOpen)
    ))
        ? WlrKeyboardFocus.OnDemand
        : WlrKeyboardFocus.None

    readonly property color accentPink: "#f38ba8"
    readonly property color accentPeach: "#fab387"
    readonly property color accentYellow: "#f9e2af"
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
            if (cal.activeTab === 0 && cal.timerService && typeof cal.timerService.refreshWorldClocks === "function") {
                cal.timerService.refreshWorldClocks()
            }
        }
    }

    onActiveTabChanged: {
        if (activeTab === 0 && cal.timerService && typeof cal.timerService.refreshWorldClocks === "function") {
            cal.timerService.refreshWorldClocks()
        }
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

    // ---- Alarm editor helpers ----
    function setAlarmDraftFrom24(hour24, minute) {
        let h = ((hour24 % 24) + 24) % 24
        let m = Math.max(0, Math.min(59, minute))
        cal.alarmDraftIsPm = h >= 12
        let h12 = h % 12
        cal.alarmDraftHour12 = h12 === 0 ? 12 : h12
        cal.alarmDraftMinute = m
    }

    function openNewAlarmEditor() {
        cal.alarmEditingId = ""
        cal.alarmDraftLabel = ""
        cal.setAlarmDraftFrom24(7, 0)
        cal.alarmDraftDays = []
        cal.alarmDraftError = ""
        cal.alarmEditorOpen = true
    }

    function openEditAlarmEditor(alarm) {
        if (!alarm) return
        cal.alarmEditingId = alarm.id || ""
        cal.alarmDraftLabel = alarm.label || ""
        cal.setAlarmDraftFrom24(alarm.hour24, alarm.minute)
        let days = []
        if (alarm.repeatDays && alarm.repeatDays.length > 0) {
            for (let i = 0; i < alarm.repeatDays.length; i++) {
                days.push(alarm.repeatDays[i])
            }
        }
        cal.alarmDraftDays = days
        cal.alarmDraftError = ""
        cal.alarmEditorOpen = true
    }

    function closeAlarmEditor() {
        cal.alarmEditorOpen = false
        cal.alarmEditingId = ""
        cal.alarmDraftError = ""
    }

    function adjustAlarmDraftHour(delta) {
        let h = ((cal.alarmDraftHour24 + delta) % 24 + 24) % 24
        cal.setAlarmDraftFrom24(h, cal.alarmDraftMinute)
    }

    function adjustAlarmDraftMinute(delta) {
        let total = ((cal.alarmDraftHour24 * 60 + cal.alarmDraftMinute + delta) % 1440 + 1440) % 1440
        cal.setAlarmDraftFrom24(Math.floor(total / 60), total % 60)
    }

    function toggleAlarmDraftDay(dayIdx) {
        let next = []
        let found = false
        for (let i = 0; i < cal.alarmDraftDays.length; i++) {
            if (cal.alarmDraftDays[i] === dayIdx) {
                found = true
            } else {
                next.push(cal.alarmDraftDays[i])
            }
        }
        if (!found) next.push(dayIdx)
        next.sort(function(a, b) { return a - b })
        cal.alarmDraftDays = next
    }

    function isAlarmDraftDaySelected(dayIdx) {
        return cal.alarmDraftDays.indexOf(dayIdx) !== -1
    }

    function sameDayArray(a, b) {
        if (!a || !b || a.length !== b.length) return false
        for (let i = 0; i < a.length; i++) {
            if (a[i] !== b[i]) return false
        }
        return true
    }

    function submitAlarmQuickTime(textValue) {
        let parsed = cal.parseTimeString(textValue)
        if (!parsed) {
            cal.alarmDraftError = "Try 7:30am, 9pm, or 21:00"
            return false
        }
        cal.alarmDraftError = ""
        cal.setAlarmDraftFrom24(parsed.hour24, parsed.minute)
        return true
    }

    function saveAlarmDraft() {
        if (!cal.timerService) return
        let lbl = cal.alarmDraftLabel.trim()
        let days = cal.alarmDraftDays.slice()
        if (cal.alarmEditingId.length > 0) {
            let existingEnabled = true
            let list = cal.timerService.alarms || []
            for (let i = 0; i < list.length; i++) {
                if (list[i].id === cal.alarmEditingId) {
                    existingEnabled = list[i].enabled
                    break
                }
            }
            cal.timerService.updateAlarm(cal.alarmEditingId, lbl, cal.alarmDraftHour24, cal.alarmDraftMinute, days, existingEnabled)
        } else {
            cal.timerService.addAlarm(lbl, cal.alarmDraftHour24, cal.alarmDraftMinute, days)
        }
        cal.closeAlarmEditor()
    }

    // ---- World clock helpers ----
    function filteredWorldZones(query) {
        let q = query ? String(query).trim().toLowerCase() : ""
        if (q.length === 0) return cal.curatedTimeZones
        let out = []
        for (let i = 0; i < cal.curatedTimeZones.length; i++) {
            let item = cal.curatedTimeZones[i]
            if (item.label.toLowerCase().indexOf(q) !== -1 || item.zone.toLowerCase().indexOf(q) !== -1) {
                out.push(item)
            }
        }
        return out
    }

    function worldClockEntry(tz) {
        if (cal.timerService && cal.timerService.worldClockTimes && cal.timerService.worldClockTimes[tz]) {
            return cal.timerService.worldClockTimes[tz]
        }
        return { time12: "--:--", dateText: "", dayDelta: "", offsetText: "" }
    }

    function formatGmtNumber(val) {
        let rounded = Math.round(val * 100) / 100
        if (Math.abs(rounded) < 0.001) return "0"
        return String(rounded)
    }

    function formatGmtTzString(val) {
        let rounded = Math.round(val * 100) / 100
        if (Math.abs(rounded) < 0.001) return "GMT+0"
        if (rounded > 0) return "GMT+" + rounded
        return "GMT" + rounded
    }

    function formatGmtPreview(val) {
        let totalMin = Math.round(val * 60)
        let sign = totalMin < 0 ? "-" : "+"
        let absMin = Math.abs(totalMin)
        let hh = Math.floor(absMin / 60)
        let mm = absMin % 60
        return cal.formatGmtTzString(val) + " (UTC" + sign + cal.pad2(hh) + ":" + cal.pad2(mm) + ")"
    }

    function parseGmtInput(textValue) {
        let s = String(textValue).trim()
        if (!/^[+-]?\d+(?:\.\d+)?$/.test(s)) return null
        let num = parseFloat(s)
        if (isNaN(num) || num < -12 || num > 14) return null
        return Math.round(num * 100) / 100
    }

    function setCustomGmtFromSlider(rawVal) {
        let snapped = Math.round(rawVal * 4) / 4
        if (snapped < -12) snapped = -12
        if (snapped > 14) snapped = 14
        cal.worldCustomGmt = snapped
        cal.worldCustomGmtText = cal.formatGmtNumber(snapped)
        if (cal.worldCustomError.length > 0) cal.worldCustomError = ""
    }

    function submitCustomWorldClock() {
        let lbl = cal.worldCustomLabel.trim()
        if (lbl.length === 0) {
            cal.worldCustomError = "Enter a city or label"
            return false
        }
        let parsed = cal.parseGmtInput(cal.worldCustomGmtText)
        if (parsed === null) {
            cal.worldCustomError = "Enter a GMT offset from -12 to +14"
            return false
        }
        let tz = cal.formatGmtTzString(parsed)
        if (cal.timerService) {
            cal.timerService.addWorldClock(lbl, tz)
            if (typeof cal.timerService.refreshWorldClocks === "function") {
                cal.timerService.refreshWorldClocks()
            }
        }
        cal.worldCustomLabel = ""
        cal.worldCustomGmt = 0
        cal.worldCustomGmtText = "0"
        cal.worldCustomError = ""
        cal.worldPickerOpen = false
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

        width: 324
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
                    spacing: 2

                    Repeater {
                        model: [
                            { label: "Cal", idx: 0 },
                            { label: "Pomo", idx: 1 },
                            { label: "Timer", idx: 2 },
                            { label: "Watch", idx: 3 },
                            { label: "Alarm", idx: 4 }
                        ]

                        Rectangle {
                            required property var modelData
                            readonly property bool selected: cal.activeTab === modelData.idx
                            readonly property bool tabActive: {
                                if (!cal.timerService) return false
                                if (modelData.idx === 1) return cal.timerService.pomoActive
                                if (modelData.idx === 2) return cal.timerService.timerActive
                                if (modelData.idx === 3) return cal.timerService.stopwatchActive
                                if (modelData.idx === 4) return cal.timerService.anyAlarmEnabled
                                    || (cal.timerService.alarmRinging && cal.timerService.alarmSource === "alarm")
                                return false
                            }
                            readonly property bool alarmTabRinging: modelData.idx === 4
                                && cal.timerService !== null
                                && cal.timerService.alarmRinging
                                && cal.timerService.alarmSource === "alarm"
                            readonly property color dotColor: {
                                if (modelData.idx === 1) return cal.pomoAccent
                                if (modelData.idx === 2) return cal.accentPink
                                if (modelData.idx === 4) return alarmTabRinging ? cal.accentPeach : cal.accentYellow
                                return cal.accentBlue
                            }

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: 6
                            color: selected ? cal.surface1 : (tabHover.containsMouse ? "#28283a" : "transparent")

                            Row {
                                anchors.centerIn: parent
                                spacing: 3

                                Text {
                                    text: modelData.label
                                    color: selected ? cal.textMain : cal.textSub
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.bold: selected
                                }

                                Rectangle {
                                    visible: tabActive
                                    width: 4
                                    height: 4
                                    radius: 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: dotColor
                                    SequentialAnimation on opacity {
                                        running: alarmTabRinging && cal.open
                                        loops: Animation.Infinite
                                        NumberAnimation { to: 0.25; duration: 450; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 1.0; duration: 450; easing.type: Easing.InOutSine }
                                    }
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

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: cal.surface1
                }

                // World Clocks
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    // Header + Add Clock toggle
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        Text {
                            text: "World Clocks"
                            color: cal.textMain
                            font.pixelSize: Theme.fontSizeSecondary
                            font.bold: true
                            Layout.fillWidth: true
                        }

                        Rectangle {
                            implicitHeight: 24
                            implicitWidth: addClockText.implicitWidth + 16
                            radius: 6
                            color: cal.worldPickerOpen
                                ? cal.surface0
                                : (addClockHover.containsMouse ? "#a5c8ff" : cal.accentBlue)

                            Text {
                                id: addClockText
                                anchors.centerIn: parent
                                text: cal.worldPickerOpen ? "Close" : "+ Add"
                                color: cal.worldPickerOpen ? cal.textMain : cal.textOnAccent
                                font.pixelSize: Theme.fontSizeSecondary
                                font.bold: true
                            }

                            MouseArea {
                                id: addClockHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    cal.worldPickerOpen = !cal.worldPickerOpen
                                    cal.worldCustomError = ""
                                    if (cal.worldPickerOpen) {
                                        cal.worldSearchText = ""
                                    }
                                }
                            }
                        }
                    }

                    // Expandable Add Clock picker
                    Rectangle {
                        Layout.fillWidth: true
                        visible: cal.worldPickerOpen
                        implicitHeight: worldPickerCol.implicitHeight + 16
                        radius: 8
                        color: "#1e1e2e"
                        border.color: cal.accentBlue
                        border.width: 1

                        ColumnLayout {
                            id: worldPickerCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 8
                            spacing: 6

                            // Search | Custom toggle
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 24
                                radius: 6
                                color: cal.surface0

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.margins: 2
                                    spacing: 2

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: 4
                                        color: !cal.worldCustomMode ? cal.surface1 : "transparent"
                                        Text {
                                            anchors.centerIn: parent
                                            text: "Search"
                                            color: !cal.worldCustomMode ? cal.textMain : cal.textSub
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.bold: !cal.worldCustomMode
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                cal.worldCustomMode = false
                                                cal.worldCustomError = ""
                                            }
                                        }
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        radius: 4
                                        color: cal.worldCustomMode ? cal.surface1 : "transparent"
                                        Text {
                                            anchors.centerIn: parent
                                            text: "Custom"
                                            color: cal.worldCustomMode ? cal.textMain : cal.textSub
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.bold: cal.worldCustomMode
                                        }
                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                cal.worldCustomMode = true
                                                cal.worldCustomError = ""
                                            }
                                        }
                                    }
                                }
                            }

                            // Search mode
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                visible: !cal.worldCustomMode

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 24
                                    radius: 6
                                    color: cal.surface0
                                    border.color: worldSearchInput.activeFocus ? cal.accentBlue : cal.surface1
                                    border.width: 1

                                    Text {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        text: "Search city or timezone..."
                                        color: cal.textMuted
                                        font.pixelSize: Theme.fontSizeSmall
                                        visible: worldSearchInput.text.length === 0 && !worldSearchInput.activeFocus
                                    }

                                    TextInput {
                                        id: worldSearchInput
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        verticalAlignment: Text.AlignVCenter
                                        color: cal.textMain
                                        selectionColor: cal.accentBlue
                                        selectedTextColor: cal.textOnAccent
                                        font.pixelSize: Theme.fontSizeSmall
                                        clip: true
                                        text: cal.worldSearchText
                                        onTextEdited: cal.worldSearchText = text
                                    }
                                }

                                ListView {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 112
                                    spacing: 3
                                    clip: true
                                    model: cal.filteredWorldZones(cal.worldSearchText)

                                    delegate: Rectangle {
                                        required property var modelData
                                        width: ListView.view.width
                                        height: 24
                                        radius: 5
                                        color: tzRowHover.containsMouse ? cal.surface1 : cal.surface0

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 8
                                            spacing: 6

                                            Text {
                                                text: modelData.label
                                                color: cal.textMain
                                                font.pixelSize: Theme.fontSizeSecondary
                                                font.bold: true
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: modelData.zone
                                                color: cal.textMuted
                                                font.pixelSize: Theme.fontSizeSmall
                                                horizontalAlignment: Text.AlignRight
                                                elide: Text.ElideLeft
                                            }
                                        }

                                        MouseArea {
                                            id: tzRowHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (cal.timerService) {
                                                    cal.timerService.addWorldClock(modelData.label, modelData.zone)
                                                    if (typeof cal.timerService.refreshWorldClocks === "function") {
                                                        cal.timerService.refreshWorldClocks()
                                                    }
                                                }
                                                cal.worldSearchText = ""
                                                cal.worldPickerOpen = false
                                            }
                                        }
                                    }
                                }
                            }

                            // Custom mode
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                visible: cal.worldCustomMode

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 24
                                    radius: 6
                                    color: cal.surface0
                                    border.color: customLabelInput.activeFocus ? cal.accentBlue : cal.surface1
                                    border.width: 1

                                    Text {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        text: "City / Label (e.g. Dhaka)"
                                        color: cal.textMuted
                                        font.pixelSize: Theme.fontSizeSmall
                                        visible: customLabelInput.text.length === 0 && !customLabelInput.activeFocus
                                    }

                                    TextInput {
                                        id: customLabelInput
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        verticalAlignment: Text.AlignVCenter
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSmall
                                        clip: true
                                        text: cal.worldCustomLabel
                                        onTextEdited: {
                                            cal.worldCustomLabel = text
                                            if (cal.worldCustomError.length > 0) cal.worldCustomError = ""
                                        }
                                    }
                                }

                                // GMT offset header + decimal number input
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Text {
                                        text: "GMT Offset"
                                        color: cal.textSub
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.bold: true
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: cal.formatGmtPreview(cal.worldCustomGmt)
                                        color: cal.accentBlue
                                        font.pixelSize: Theme.fontSizeSmall
                                        horizontalAlignment: Text.AlignRight
                                        elide: Text.ElideRight
                                    }

                                    Rectangle {
                                        implicitWidth: 56
                                        implicitHeight: 22
                                        radius: 5
                                        color: cal.surface0
                                        border.color: customGmtInput.activeFocus ? cal.accentBlue : cal.surface1
                                        border.width: 1

                                        TextInput {
                                            id: customGmtInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 6
                                            anchors.rightMargin: 6
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                            color: cal.textMain
                                            selectionColor: cal.accentBlue
                                            selectedTextColor: cal.textOnAccent
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.bold: true
                                            clip: true
                                            text: cal.worldCustomGmtText
                                            onTextEdited: {
                                                cal.worldCustomGmtText = text
                                                if (cal.worldCustomError.length > 0) cal.worldCustomError = ""
                                                let parsed = cal.parseGmtInput(text)
                                                if (parsed !== null) {
                                                    cal.worldCustomGmt = parsed
                                                }
                                            }
                                            onAccepted: cal.submitCustomWorldClock()
                                        }
                                    }
                                }

                                // GMT slider (-12 to +14, step 0.25)
                                Item {
                                    id: gmtSlider
                                    Layout.fillWidth: true
                                    implicitHeight: 20

                                    readonly property real minVal: -12.0
                                    readonly property real maxVal: 14.0
                                    readonly property real ratio: Math.max(0, Math.min(1, (cal.worldCustomGmt - minVal) / (maxVal - minVal)))
                                    readonly property real zeroRatio: (0 - minVal) / (maxVal - minVal)

                                    Rectangle {
                                        id: gmtTrack
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        height: 4
                                        radius: 2
                                        color: cal.surface1

                                        // Active bar from GMT+0 to current offset
                                        Rectangle {
                                            readonly property real startX: Math.min(gmtSlider.zeroRatio, gmtSlider.ratio) * parent.width
                                            readonly property real endX: Math.max(gmtSlider.zeroRatio, gmtSlider.ratio) * parent.width
                                            x: startX
                                            width: Math.max(0, endX - startX)
                                            height: parent.height
                                            radius: 2
                                            color: cal.accentBlue
                                        }

                                        // Zero tick marker
                                        Rectangle {
                                            x: gmtSlider.zeroRatio * parent.width - 1
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 2
                                            height: 8
                                            radius: 1
                                            color: cal.textMuted
                                        }
                                    }

                                    Rectangle {
                                        width: 12
                                        height: 12
                                        radius: 6
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: Math.max(0, Math.min(parent.width - width, gmtSlider.ratio * (parent.width - width)))
                                        color: cal.accentBlue
                                        border.color: cal.textOnAccent
                                        border.width: 1
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor

                                        function updateFromX(mx) {
                                            let frac = Math.max(0, Math.min(1, mx / Math.max(1, width)))
                                            let raw = gmtSlider.minVal + frac * (gmtSlider.maxVal - gmtSlider.minVal)
                                            cal.setCustomGmtFromSlider(raw)
                                        }

                                        onPressed: (mouse) => updateFromX(mouse.x)
                                        onPositionChanged: (mouse) => {
                                            if (pressed) updateFromX(mouse.x)
                                        }
                                        onWheel: (wheel) => {
                                            if (wheel.angleDelta.y > 0) cal.setCustomGmtFromSlider(cal.worldCustomGmt + 0.25)
                                            else if (wheel.angleDelta.y < 0) cal.setCustomGmtFromSlider(cal.worldCustomGmt - 0.25)
                                        }
                                    }
                                }

                                // Scale labels
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: "-12"
                                        color: cal.textMuted
                                        font.pixelSize: Theme.fontSizeSmall - 1
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: "0"
                                        color: cal.textMuted
                                        font.pixelSize: Theme.fontSizeSmall - 1
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: "+14"
                                        color: cal.textMuted
                                        font.pixelSize: Theme.fontSizeSmall - 1
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    visible: cal.worldCustomError.length > 0
                                    text: cal.worldCustomError
                                    color: cal.accentPink
                                    font.pixelSize: Theme.fontSizeSmall
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 24
                                    radius: 6
                                    color: customAddHover.containsMouse ? "#a5c8ff" : cal.accentBlue
                                    Text {
                                        anchors.centerIn: parent
                                        text: "Add Clock"
                                        color: cal.textOnAccent
                                        font.pixelSize: Theme.fontSizeSecondary
                                        font.bold: true
                                    }
                                    MouseArea {
                                        id: customAddHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.submitCustomWorldClock()
                                    }
                                }
                            }
                        }
                    }

                    // World clocks list
                    Rectangle {
                        Layout.fillWidth: true
                        readonly property int count: cal.timerService ? (cal.timerService.worldClocks || []).length : 0
                        Layout.preferredHeight: count === 0 ? 58 : Math.min(180, count * 48 + Math.max(0, count - 1) * 4 + 10)
                        radius: 8
                        color: "#1e1e2e"
                        border.color: cal.surface1
                        border.width: 1
                        clip: true

                        Text {
                            anchors.centerIn: parent
                            visible: !cal.timerService || (cal.timerService.worldClocks || []).length === 0
                            text: "No world clocks added"
                            color: cal.textMuted
                            font.pixelSize: Theme.fontSizeSecondary
                        }

                        ListView {
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 5
                            clip: true
                            visible: cal.timerService !== null && (cal.timerService.worldClocks || []).length > 0
                            model: cal.timerService ? cal.timerService.worldClocks : []

                            delegate: Rectangle {
                                required property var modelData
                                readonly property var info: cal.worldClockEntry(modelData.timeZone)
                                width: ListView.view.width
                                height: 48
                                radius: 7
                                color: cal.surface0

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 6
                                    spacing: 6

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 1

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 5

                                            Text {
                                                text: modelData.label
                                                color: cal.textMain
                                                font.pixelSize: Theme.fontSize
                                                font.bold: true
                                                elide: Text.ElideRight
                                            }

                                            Rectangle {
                                                visible: info.dayDelta && info.dayDelta.length > 0
                                                implicitHeight: 14
                                                implicitWidth: deltaBadgeText.implicitWidth + 8
                                                radius: 7
                                                color: Qt.rgba(cal.accentBlue.r, cal.accentBlue.g, cal.accentBlue.b, 0.18)
                                                Text {
                                                    id: deltaBadgeText
                                                    anchors.centerIn: parent
                                                    text: info.dayDelta || ""
                                                    color: cal.accentBlue
                                                    font.pixelSize: Theme.fontSizeSmall - 1
                                                    font.bold: true
                                                }
                                            }
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: {
                                                let parts = []
                                                if (info.offsetText && info.offsetText.length > 0) parts.push(info.offsetText)
                                                if (info.dateText && info.dateText.length > 0) parts.push(info.dateText)
                                                if (parts.length === 0) return modelData.timeZone
                                                return parts.join(" · ")
                                            }
                                            color: cal.textSub
                                            font.pixelSize: Theme.fontSizeSmall
                                            elide: Text.ElideRight
                                        }
                                    }

                                    Text {
                                        text: info.time12 || "--:--"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeTitle + 3
                                        font.bold: true
                                    }

                                    Rectangle {
                                        implicitWidth: 20
                                        implicitHeight: 20
                                        radius: 5
                                        color: wDelHover.containsMouse ? Qt.rgba(cal.accentPink.r, cal.accentPink.g, cal.accentPink.b, 0.2) : "transparent"
                                        Text {
                                            anchors.centerIn: parent
                                            text: "×"
                                            color: wDelHover.containsMouse ? cal.accentPink : cal.textMuted
                                            font.pixelSize: Theme.fontSizeTitle
                                        }
                                        MouseArea {
                                            id: wDelHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (cal.timerService) cal.timerService.removeWorldClock(modelData.id)
                                        }
                                    }
                                }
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

            // ===================== TAB 4: ALARM =====================
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                visible: cal.activeTab === 4

                // Header + New Alarm toggle
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "Alarms"
                        color: cal.textMain
                        font.pixelSize: Theme.fontSizeTitle
                        font.bold: true
                    }

                    Rectangle {
                        visible: cal.timerService !== null && (cal.timerService.alarms || []).length > 0
                        implicitHeight: 16
                        implicitWidth: alarmCountText.implicitWidth + 10
                        radius: 8
                        color: cal.surface0
                        Text {
                            id: alarmCountText
                            anchors.centerIn: parent
                            text: cal.timerService ? String((cal.timerService.alarms || []).length) : "0"
                            color: cal.accentYellow
                            font.pixelSize: Theme.fontSizeSmall
                            font.bold: true
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        implicitHeight: 24
                        implicitWidth: newAlarmBtnText.implicitWidth + 16
                        radius: 6
                        color: cal.alarmEditorOpen
                            ? cal.surface0
                            : (newAlarmHover.containsMouse ? "#fae9c3" : cal.accentYellow)

                        Text {
                            id: newAlarmBtnText
                            anchors.centerIn: parent
                            text: cal.alarmEditorOpen ? "Close" : "+ New Alarm"
                            color: cal.alarmEditorOpen ? cal.textMain : cal.textOnAccent
                            font.pixelSize: Theme.fontSizeSecondary
                            font.bold: true
                        }

                        MouseArea {
                            id: newAlarmHover
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (cal.alarmEditorOpen) {
                                    cal.closeAlarmEditor()
                                } else {
                                    cal.openNewAlarmEditor()
                                }
                            }
                        }
                    }
                }

                // Creator / Editor Card
                Rectangle {
                    Layout.fillWidth: true
                    visible: cal.alarmEditorOpen
                    implicitHeight: alarmEditorCol.implicitHeight + 16
                    radius: 8
                    color: "#1e1e2e"
                    border.color: cal.accentYellow
                    border.width: 1

                    ColumnLayout {
                        id: alarmEditorCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 8
                        spacing: 7

                        Text {
                            text: cal.alarmEditingId.length > 0 ? "Edit Alarm" : "New Alarm"
                            color: cal.accentYellow
                            font.pixelSize: Theme.fontSizeSecondary
                            font.bold: true
                        }

                        // Label input
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 26
                            radius: 6
                            color: cal.surface0
                            border.color: alarmLabelInput.activeFocus ? cal.accentYellow : cal.surface1
                            border.width: 1

                            Text {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                text: "Label (e.g. Wake up, Standup, Tea)"
                                color: cal.textMuted
                                font.pixelSize: Theme.fontSizeSecondary
                                elide: Text.ElideRight
                                visible: alarmLabelInput.text.length === 0 && !alarmLabelInput.activeFocus
                            }

                            TextInput {
                                id: alarmLabelInput
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 8
                                verticalAlignment: Text.AlignVCenter
                                color: cal.textMain
                                selectionColor: cal.accentYellow
                                selectedTextColor: cal.textOnAccent
                                font.pixelSize: Theme.fontSizeSecondary
                                clip: true
                                text: cal.alarmDraftLabel
                                onTextEdited: cal.alarmDraftLabel = text
                            }
                        }

                        // Hour / Minute / AM-PM steppers
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            // Hour
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Rectangle {
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: 6
                                    color: aHDecHover.containsMouse ? cal.surface1 : cal.surface0
                                    Text {
                                        anchors.centerIn: parent
                                        text: "−"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: aHDecHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.adjustAlarmDraftHour(-1)
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 22
                                    radius: 6
                                    color: "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: cal.pad2(cal.alarmDraftHour12)
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSize
                                        font.bold: true
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.SizeVerCursor
                                        onWheel: (wheel) => {
                                            if (wheel.angleDelta.y > 0) cal.adjustAlarmDraftHour(1)
                                            else if (wheel.angleDelta.y < 0) cal.adjustAlarmDraftHour(-1)
                                        }
                                    }
                                }

                                Rectangle {
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: 6
                                    color: aHIncHover.containsMouse ? cal.surface1 : cal.surface0
                                    Text {
                                        anchors.centerIn: parent
                                        text: "+"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: aHIncHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.adjustAlarmDraftHour(1)
                                    }
                                }
                            }

                            Text {
                                text: ":"
                                color: cal.textMuted
                                font.pixelSize: Theme.fontSize
                                font.bold: true
                            }

                            // Minute
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 2

                                Rectangle {
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: 6
                                    color: aMDecHover.containsMouse ? cal.surface1 : cal.surface0
                                    Text {
                                        anchors.centerIn: parent
                                        text: "−"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: aMDecHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.adjustAlarmDraftMinute(-1)
                                    }
                                }

                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 22
                                    radius: 6
                                    color: "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: cal.pad2(cal.alarmDraftMinute)
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSize
                                        font.bold: true
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.SizeVerCursor
                                        onWheel: (wheel) => {
                                            if (wheel.angleDelta.y > 0) cal.adjustAlarmDraftMinute(1)
                                            else if (wheel.angleDelta.y < 0) cal.adjustAlarmDraftMinute(-1)
                                        }
                                    }
                                }

                                Rectangle {
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: 6
                                    color: aMIncHover.containsMouse ? cal.surface1 : cal.surface0
                                    Text {
                                        anchors.centerIn: parent
                                        text: "+"
                                        color: cal.textMain
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: aMIncHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.adjustAlarmDraftMinute(1)
                                    }
                                }
                            }

                            // AM/PM
                            Rectangle {
                                implicitWidth: 42
                                implicitHeight: 22
                                radius: 6
                                color: aApHover.containsMouse ? cal.surface1 : cal.surface0
                                border.color: cal.surface1
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: cal.alarmDraftIsPm ? "PM" : "AM"
                                    color: cal.accentYellow
                                    font.pixelSize: Theme.fontSizeSecondary
                                    font.bold: true
                                }
                                MouseArea {
                                    id: aApHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: cal.alarmDraftIsPm = !cal.alarmDraftIsPm
                                    onWheel: (wheel) => {
                                        if (wheel.angleDelta.y !== 0) cal.alarmDraftIsPm = !cal.alarmDraftIsPm
                                    }
                                }
                            }
                        }

                        // Quick time parse row
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 24
                                radius: 6
                                color: cal.surface0
                                border.color: cal.alarmDraftError.length > 0
                                    ? cal.accentPink
                                    : (alarmQuickInput.activeFocus ? cal.accentYellow : cal.surface1)
                                border.width: 1

                                Text {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    text: "Quick time: 7:30am, 21:00"
                                    color: cal.textMuted
                                    font.pixelSize: Theme.fontSizeSmall
                                    elide: Text.ElideRight
                                    visible: alarmQuickInput.text.length === 0 && !alarmQuickInput.activeFocus
                                }

                                TextInput {
                                    id: alarmQuickInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    verticalAlignment: Text.AlignVCenter
                                    color: cal.textMain
                                    selectionColor: cal.accentYellow
                                    selectedTextColor: cal.textOnAccent
                                    font.pixelSize: Theme.fontSizeSmall
                                    clip: true
                                    onTextChanged: if (cal.alarmDraftError.length > 0) cal.alarmDraftError = ""
                                    onAccepted: {
                                        if (cal.submitAlarmQuickTime(text)) {
                                            text = ""
                                            focus = false
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                implicitWidth: 34
                                implicitHeight: 24
                                radius: 6
                                color: aSetHover.containsMouse ? cal.surface1 : cal.surface0
                                Text {
                                    anchors.centerIn: parent
                                    text: "Set"
                                    color: cal.textMain
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.bold: true
                                }
                                MouseArea {
                                    id: aSetHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (alarmQuickInput.text.trim().length > 0) {
                                            if (cal.submitAlarmQuickTime(alarmQuickInput.text)) {
                                                alarmQuickInput.text = ""
                                                alarmQuickInput.focus = false
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            visible: cal.alarmDraftError.length > 0
                            text: cal.alarmDraftError
                            color: cal.accentPink
                            font.pixelSize: Theme.fontSizeSmall
                        }

                        // Repeat presets
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Repeater {
                                model: [
                                    { label: "Once", days: [] },
                                    { label: "Daily", days: [0, 1, 2, 3, 4, 5, 6] },
                                    { label: "Weekdays", days: [1, 2, 3, 4, 5] },
                                    { label: "Weekends", days: [0, 6] }
                                ]

                                Rectangle {
                                    required property var modelData
                                    readonly property bool isSelected: cal.sameDayArray(cal.alarmDraftDays, modelData.days)
                                    Layout.fillWidth: true
                                    implicitHeight: 22
                                    radius: 11
                                    color: isSelected
                                        ? Qt.rgba(cal.accentYellow.r, cal.accentYellow.g, cal.accentYellow.b, 0.2)
                                        : (presetDayHover.containsMouse ? cal.surface1 : cal.surface0)
                                    border.color: isSelected ? cal.accentYellow : "transparent"
                                    border.width: 1

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: isSelected ? cal.accentYellow : cal.textSub
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.bold: isSelected
                                    }

                                    MouseArea {
                                        id: presetDayHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.alarmDraftDays = modelData.days.slice()
                                    }
                                }
                            }
                        }

                        // Individual day chips (Sun..Sat)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Repeater {
                                model: [
                                    { label: "S", idx: 0 },
                                    { label: "M", idx: 1 },
                                    { label: "T", idx: 2 },
                                    { label: "W", idx: 3 },
                                    { label: "T", idx: 4 },
                                    { label: "F", idx: 5 },
                                    { label: "S", idx: 6 }
                                ]

                                Rectangle {
                                    required property var modelData
                                    readonly property bool active: cal.isAlarmDraftDaySelected(modelData.idx)
                                    Layout.fillWidth: true
                                    implicitHeight: 22
                                    radius: 6
                                    color: active
                                        ? cal.accentYellow
                                        : (dayChipHover.containsMouse ? cal.surface1 : cal.surface0)

                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: active ? cal.textOnAccent : cal.textSub
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.bold: true
                                    }

                                    MouseArea {
                                        id: dayChipHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.toggleAlarmDraftDay(modelData.idx)
                                    }
                                }
                            }
                        }

                        // Save / Cancel
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 26
                                radius: 6
                                color: aCancelHover.containsMouse ? cal.surface1 : cal.surface0
                                Text {
                                    anchors.centerIn: parent
                                    text: "Cancel"
                                    color: cal.textSub
                                    font.pixelSize: Theme.fontSizeSecondary
                                }
                                MouseArea {
                                    id: aCancelHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: cal.closeAlarmEditor()
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 26
                                radius: 6
                                color: aSaveHover.containsMouse ? "#fae9c3" : cal.accentYellow
                                Text {
                                    anchors.centerIn: parent
                                    text: "Save"
                                    color: cal.textOnAccent
                                    font.pixelSize: Theme.fontSizeSecondary
                                    font.bold: true
                                }
                                MouseArea {
                                    id: aSaveHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: cal.saveAlarmDraft()
                                }
                            }
                        }
                    }
                }

                // Alarms list
                Rectangle {
                    Layout.fillWidth: true
                    readonly property int count: cal.timerService ? (cal.timerService.alarms || []).length : 0
                    Layout.preferredHeight: count === 0 ? 58 : Math.min(220, count * 54 + Math.max(0, count - 1) * 5 + 12)
                    radius: 8
                    color: "#1e1e2e"
                    border.color: cal.surface1
                    border.width: 1
                    clip: true

                    Text {
                        anchors.centerIn: parent
                        visible: !cal.timerService || (cal.timerService.alarms || []).length === 0
                        text: "No alarms set"
                        color: cal.textMuted
                        font.pixelSize: Theme.fontSizeSecondary
                    }

                    ListView {
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 5
                        clip: true
                        visible: cal.timerService !== null && (cal.timerService.alarms || []).length > 0
                        model: cal.timerService ? cal.timerService.alarms : []

                        delegate: Rectangle {
                            required property var modelData
                            width: ListView.view.width
                            height: 54
                            radius: 7
                            color: cal.surface0
                            border.color: modelData.enabled
                                ? Qt.rgba(cal.accentYellow.r, cal.accentYellow.g, cal.accentYellow.b, 0.35)
                                : "transparent"
                            border.width: 1

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    Text {
                                        text: cal.timerService
                                            ? cal.timerService.formatTime12(modelData.hour24, modelData.minute)
                                            : ""
                                        color: modelData.enabled ? cal.textMain : cal.textMuted
                                        font.pixelSize: Theme.fontSizeTitle + 2
                                        font.bold: true
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 5

                                        Text {
                                            visible: modelData.label && modelData.label.length > 0
                                            text: modelData.label || ""
                                            color: modelData.enabled ? cal.accentYellow : cal.textMuted
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.bold: true
                                            elide: Text.ElideRight
                                        }

                                        Text {
                                            Layout.fillWidth: true
                                            text: cal.timerService
                                                ? cal.timerService.alarmRepeatSummary(modelData.repeatDays || [])
                                                : "Once"
                                            color: cal.textSub
                                            font.pixelSize: Theme.fontSizeSmall
                                            elide: Text.ElideRight
                                        }
                                    }
                                }

                                // Enable toggle switch
                                Rectangle {
                                    implicitWidth: 32
                                    implicitHeight: 18
                                    radius: 9
                                    color: modelData.enabled ? cal.accentYellow : cal.surface1

                                    Rectangle {
                                        width: 14
                                        height: 14
                                        radius: 7
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: modelData.enabled ? parent.width - width - 2 : 2
                                        color: modelData.enabled ? cal.textOnAccent : cal.textMuted
                                        Behavior on x { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (cal.timerService) cal.timerService.toggleAlarm(modelData.id)
                                    }
                                }

                                // Edit button
                                Rectangle {
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: 6
                                    color: aEditHover.containsMouse ? cal.surface1 : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "✎"
                                        color: aEditHover.containsMouse ? cal.textMain : cal.textSub
                                        font.pixelSize: Theme.fontSizeSecondary
                                    }
                                    MouseArea {
                                        id: aEditHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: cal.openEditAlarmEditor(modelData)
                                    }
                                }

                                // Delete button
                                Rectangle {
                                    implicitWidth: 22
                                    implicitHeight: 22
                                    radius: 6
                                    color: aDelHover.containsMouse ? Qt.rgba(cal.accentPink.r, cal.accentPink.g, cal.accentPink.b, 0.2) : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "×"
                                        color: aDelHover.containsMouse ? cal.accentPink : cal.textMuted
                                        font.pixelSize: Theme.fontSizeTitle
                                    }
                                    MouseArea {
                                        id: aDelHover
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (cal.timerService) {
                                                if (cal.alarmEditingId === modelData.id) cal.closeAlarmEditor()
                                                cal.timerService.removeAlarm(modelData.id)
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
