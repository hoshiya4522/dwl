import Quickshell
import Quickshell.Io
import QtQuick

Item {
    id: root
    visible: false

    // Notification / sound config
    property bool soundEnabled: true
    onSoundEnabledChanged: {
        if (!soundEnabled) root._stopAlarmSound()
    }
    Component.onDestruction: root._stopAlarmSound()
    property string alarmSound: "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"
    property string completionSound: "/usr/share/sounds/freedesktop/stereo/complete.oga"
    property string fallbackSound: "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga"

    // --- Alarm & Snooze State ---
    property bool alarmRinging: false
    property string alarmSource: "" // "" | "pomo" | "timer" | "alarm"
    property string alarmTitle: ""
    property string alarmBody: ""
    property int alarmSnoozeCount: 0
    property int defaultSnoozeMinutes: 5
    property real alarmStartedAtMs: 0
    property bool alarmRepeatSound: true
    property int alarmRepeatIntervalMs: 5000
    property bool pomoSnoozeActive: false

    property int _alarmSoundMaxDurationMs: 5 * 60 * 1000
    property bool _alarmSoundCapped: false
    property string _snoozedPomoTitle: ""
    property string _snoozedPomoBody: ""
    property bool _timerSnoozeActive: false
    property real _alarmSnoozeDueMs: 0
    property string _alarmSnoozeTitle: ""
    property string _alarmSnoozeBody: ""

    // --- Saved Alarms ---
    property var alarms: [] // [{ id, label, hour24, minute, enabled, repeatDays }]
    readonly property bool anyAlarmEnabled: {
        for (let i = 0; i < alarms.length; i++) {
            if (alarms[i] && alarms[i].enabled) return true
        }
        return false
    }
    property string _lastAlarmMinuteKey: ""

    // --- World Clocks ---
    property var worldClocks: [] // [{ id, label, timeZone }]
    property real worldClockNowMs: Date.now()
    property var _worldClockTimes: ({})
    readonly property var worldClockTimes: _worldClockTimes
    property bool _stateLoaded: false
    property bool _pendingWorldClockRefresh: false
    property bool _pendingClockStateSave: false

    // --- Pomodoro ---
    property int pomoWorkMinutes: 25
    property int pomoShortBreakMinutes: 5
    property int pomoLongBreakMinutes: 15
    property int pomoCyclesBeforeLong: 4

    property bool pomoRunning: false
    property string pomoPhase: "work" // "work" | "shortBreak" | "longBreak"
    property int pomoCycle: 1
    property real pomoTotalMs: 25 * 60 * 1000
    property real pomoRemainingMs: 25 * 60 * 1000

    readonly property int pomoRemainingSec: Math.ceil(Math.max(0, pomoRemainingMs) / 1000)
    readonly property int pomoTotalSec: Math.round(pomoTotalMs / 1000)
    readonly property real pomoProgress: pomoTotalMs > 0
        ? Math.max(0, Math.min(1, pomoRemainingMs / pomoTotalMs))
        : 0
    readonly property bool pomoActive: pomoRunning
        || (pomoTotalMs > 0 && pomoRemainingMs < pomoTotalMs)

    // --- Timer (countdown & until target wall-clock time) ---
    property int timerSetSeconds: 300
    property bool timerRunning: false
    property bool timerUntilActive: false
    property real timerTargetMs: 0
    property real timerTotalMs: 300 * 1000
    property real timerRemainingMs: 300 * 1000

    readonly property int timerRemainingSec: Math.ceil(Math.max(0, timerRemainingMs) / 1000)
    readonly property int timerTotalSec: Math.round(timerTotalMs / 1000)
    readonly property real timerProgress: timerTotalMs > 0
        ? Math.max(0, Math.min(1, timerRemainingMs / timerTotalMs))
        : 0
    readonly property bool timerActive: timerRunning
        || (timerTotalMs > 0 && timerRemainingMs < timerTotalMs)
    readonly property string timerTargetText: timerUntilActive && timerTargetMs > 0
        ? _formatClockTime(timerTargetMs)
        : ""

    // --- Stopwatch ---
    property bool stopwatchRunning: false
    property real stopwatchElapsedMs: 0
    property var stopwatchLaps: []
    property real _lastLapTotalMs: 0

    readonly property bool stopwatchActive: stopwatchRunning || stopwatchElapsedMs > 0

    // --- Bar Summary Properties ---
    readonly property bool anyActive: pomoActive || timerActive || stopwatchActive
    readonly property bool hasProgress: pomoActive || timerActive

    readonly property string _progressMode: {
        if (pomoRunning) return "pomo"
        if (timerRunning) return "timer"
        if (pomoActive) return "pomo"
        if (timerActive) return "timer"
        return "none"
    }

    readonly property string barMode: {
        if (pomoRunning) return "pomo"
        if (timerRunning) return "timer"
        if (stopwatchRunning) return "stopwatch"
        if (pomoActive) return "pomo"
        if (timerActive) return "timer"
        if (stopwatchActive) return "stopwatch"
        return "none"
    }

    readonly property string barPhase: _progressMode === "pomo" ? pomoPhase : ""

    readonly property real barProgress: {
        if (_progressMode === "pomo") return pomoProgress
        if (_progressMode === "timer") return timerProgress
        return 0
    }

    readonly property bool barRunning: {
        if (barMode === "pomo") return pomoRunning
        if (barMode === "timer") return timerRunning
        if (barMode === "stopwatch") return stopwatchRunning
        return false
    }

    readonly property string barTimeText: {
        if (barMode === "pomo") return formatCountdown(pomoRemainingSec)
        if (barMode === "timer") return formatCountdown(timerRemainingSec)
        if (barMode === "stopwatch") return formatStopwatch(stopwatchElapsedMs)
        return ""
    }

    readonly property string barLabel: {
        if (root.alarmRinging) {
            if (root.alarmSource === "pomo") return "Focus · ringing"
            if (root.alarmSource === "timer") return "Timer · ringing"
            if (root.alarmSource === "alarm") return "Alarm · ringing"
            return "Alarm"
        }
        if (barMode === "none") return ""
        let label = ""
        if (barMode === "pomo") {
            if (root.pomoSnoozeActive) label = "Snooze"
            else if (pomoPhase === "shortBreak") label = "Break"
            else if (pomoPhase === "longBreak") label = "Long Break"
            else label = "Focus"
        } else if (barMode === "timer") {
            label = root.timerUntilActive ? "Until" : "Timer"
        } else if (barMode === "stopwatch") {
            label = "Watch"
        }
        return barRunning ? label : (label + " · paused")
    }

    readonly property string barHoverText: {
        if (root.alarmRinging) {
            let base = root.alarmTitle.length > 0 ? root.alarmTitle : "Alarm ringing"
            if (root.alarmBody.length > 0) return base + " · " + root.alarmBody
            return base
        }
        if (barMode === "none") return ""
        let label = ""
        if (barMode === "pomo") {
            label = root.pomoSnoozeActive
                ? (pomoPhaseLabel(pomoPhase) + " (snoozed)")
                : pomoPhaseLabel(pomoPhase)
        } else if (barMode === "timer") {
            label = root.timerUntilActive && root.timerTargetText.length > 0
                ? ("Until " + root.timerTargetText)
                : "Timer"
        } else if (barMode === "stopwatch") {
            label = "Stopwatch"
        }
        let suffix = barRunning ? "" : " (paused)"
        return label + " · " + barTimeText + suffix
    }

    // --- Internal Clock Loop ---
    property real _lastTickMs: 0

    Timer {
        id: tickTimer
        interval: 100
        repeat: true
        running: root.pomoRunning || root.timerRunning || root.stopwatchRunning

        onRunningChanged: {
            if (running) {
                root._lastTickMs = Date.now()
            }
        }

        onTriggered: {
            let now = Date.now()
            let delta = root._lastTickMs > 0 ? Math.max(0, now - root._lastTickMs) : interval
            root._lastTickMs = now

            if (root.stopwatchRunning) {
                root.stopwatchElapsedMs += delta
            }

            if (root.timerRunning) {
                if (root.timerUntilActive && root.timerTargetMs > 0) {
                    root.timerRemainingMs = root.timerTargetMs - now
                } else {
                    root.timerRemainingMs -= delta
                }
                if (root.timerRemainingMs <= 0) {
                    root._finishTimer()
                }
            }

            if (root.pomoRunning) {
                root.pomoRemainingMs -= delta
                if (root.pomoRemainingMs <= 0) {
                    if (root.pomoSnoozeActive) {
                        root.pomoRunning = false
                        root.pomoRemainingMs = 0
                        let title = root._snoozedPomoTitle.length > 0
                            ? root._snoozedPomoTitle
                            : "Pomodoro alert"
                        let body = root._snoozedPomoBody.length > 0
                            ? root._snoozedPomoBody
                            : ("Next: " + root.pomoPhaseLabel(root.pomoPhase))
                        root._triggerAlarm("pomo", title, body, true)
                    } else {
                        root._advancePomoPhase(true)
                    }
                }
            }
        }
    }

    Process {
        id: alarmSoundProc
        command: []
        running: false
    }

    Timer {
        id: alarmSoundTimer
        interval: Math.max(1000, root.alarmRepeatIntervalMs)
        repeat: true
        running: root.alarmRinging
            && root.alarmRepeatSound
            && root.soundEnabled
            && !root._alarmSoundCapped

        onTriggered: {
            if (!root.alarmRinging || root._alarmSoundCapped || !root.soundEnabled) {
                alarmSoundTimer.stop()
                root._stopAlarmSound()
                return
            }
            if (root.alarmStartedAtMs > 0
                && (Date.now() - root.alarmStartedAtMs) >= root._alarmSoundMaxDurationMs) {
                root._alarmSoundCapped = true
                root._stopAlarmSound()
                return
            }
            root._playAlarmSound()
        }
    }

    // --- Helpers ---
    function _clampInt(val, minVal, maxVal) {
        let n = Math.round(Number(val))
        if (isNaN(n)) return minVal
        return Math.max(minVal, Math.min(maxVal, n))
    }

    function _pad2(n) {
        let v = Math.floor(Math.max(0, n))
        return v < 10 ? "0" + v : String(v)
    }

    function formatCountdown(totalSec) {
        let s = Math.max(0, Math.floor(totalSec))
        let h = Math.floor(s / 3600)
        let m = Math.floor((s % 3600) / 60)
        let rem = s % 60
        if (h > 0) {
            return h + ":" + _pad2(m) + ":" + _pad2(rem)
        }
        return _pad2(m) + ":" + _pad2(rem)
    }

    function formatStopwatch(ms) {
        let total = Math.max(0, Math.floor(ms))
        let tenths = Math.floor((total % 1000) / 100)
        let totalSec = Math.floor(total / 1000)
        let h = Math.floor(totalSec / 3600)
        let m = Math.floor((totalSec % 3600) / 60)
        let s = totalSec % 60
        if (h > 0) {
            return h + ":" + _pad2(m) + ":" + _pad2(s) + "." + tenths
        }
        return _pad2(m) + ":" + _pad2(s) + "." + tenths
    }

    function pomoPhaseLabel(phase) {
        if (phase === "shortBreak") return "Short Break"
        if (phase === "longBreak") return "Long Break"
        return "Focus"
    }

    function _pomoDurationMs(phase) {
        if (phase === "shortBreak") return root.pomoShortBreakMinutes * 60 * 1000
        if (phase === "longBreak") return root.pomoLongBreakMinutes * 60 * 1000
        return root.pomoWorkMinutes * 60 * 1000
    }

    function _formatClockTime(ms) {
        if (ms <= 0) return ""
        let target = new Date(ms)
        let h24 = target.getHours()
        let m = target.getMinutes()
        let suffix = h24 >= 12 ? "PM" : "AM"
        let h12 = h24 % 12
        if (h12 === 0) h12 = 12
        let text = h12 + ":" + _pad2(m) + " " + suffix
        let now = new Date()
        if (target.getFullYear() !== now.getFullYear()
            || target.getMonth() !== now.getMonth()
            || target.getDate() !== now.getDate()) {
            text += " (tomorrow)"
        }
        return text
    }

    function _computeUntilTargetMs(hour24, minute) {
        let h = root._clampInt(hour24, 0, 23)
        let m = root._clampInt(minute, 0, 59)
        let now = new Date()
        let target = new Date(now.getFullYear(), now.getMonth(), now.getDate(), h, m, 0, 0)
        if (target.getTime() <= now.getTime()) {
            target.setDate(target.getDate() + 1)
        }
        return target.getTime()
    }

    function computeUntilSeconds(hour24, minute) {
        let nowMs = Date.now()
        let targetMs = root._computeUntilTargetMs(hour24, minute)
        let diffSec = Math.ceil((targetMs - nowMs) / 1000)
        return Math.max(1, Math.min(86400, diffSec))
    }

    function _stopAlarmSound() {
        if (alarmSoundProc.running) {
            alarmSoundProc.running = false
        }
    }

    function _playAlarmSound() {
        if (!root.soundEnabled || !root.alarmRinging || root._alarmSoundCapped) return
        if (alarmSoundProc.running) return
        let snd = root.alarmSound && root.alarmSound.length > 0
            ? root.alarmSound
            : (root.completionSound && root.completionSound.length > 0
                ? root.completionSound
                : root.fallbackSound)
        alarmSoundProc.command = ["pw-play", snd]
        alarmSoundProc.running = true
    }

    function _triggerAlarm(source, title, body, preserveSnoozeCount) {
        root.alarmSource = source
        root.alarmTitle = title
        root.alarmBody = body
        if (!preserveSnoozeCount) {
            root.alarmSnoozeCount = 0
        }
        root.alarmStartedAtMs = Date.now()
        root._alarmSoundCapped = false
        root.alarmRinging = true

        Quickshell.execDetached([
            "notify-send",
            "-u", "critical",
            "-a", "Quickshell Timer",
            "-i", "alarm-symbolic",
            title,
            body
        ])
        root._playAlarmSound()
    }

    function dismissAlarm() {
        root.alarmRinging = false
        root.alarmSource = ""
        root.alarmTitle = ""
        root.alarmBody = ""
        root.alarmSnoozeCount = 0
        root.alarmStartedAtMs = 0
        root._alarmSoundCapped = false
        root.pomoSnoozeActive = false
        root._snoozedPomoTitle = ""
        root._snoozedPomoBody = ""
        root._timerSnoozeActive = false
        root._alarmSnoozeDueMs = 0
        root._alarmSnoozeTitle = ""
        root._alarmSnoozeBody = ""
        alarmSoundTimer.stop()
        root._stopAlarmSound()
    }

    function snoozeAlarm(minutes) {
        let source = root.alarmSource
        if (source !== "timer" && source !== "pomo" && source !== "alarm") {
            root.dismissAlarm()
            return
        }
        let minVal = (minutes === undefined || minutes === null || isNaN(Number(minutes)))
            ? root.defaultSnoozeMinutes
            : Number(minutes)
        let clampedMin = root._clampInt(minVal, 1, 60)
        let durMs = clampedMin * 60 * 1000

        let prevTitle = root.alarmTitle
        let prevBody = root.alarmBody
        let nextCount = root.alarmSnoozeCount + 1

        root.alarmRinging = false
        root.alarmStartedAtMs = 0
        root._alarmSoundCapped = false
        alarmSoundTimer.stop()
        root._stopAlarmSound()
        root.alarmSnoozeCount = nextCount
        root.alarmTitle = ""
        root.alarmBody = ""
        root.alarmSource = ""

        if (source === "timer") {
            root._timerSnoozeActive = true
            root.timerUntilActive = false
            root.timerTargetMs = 0
            root.timerSetSeconds = clampedMin * 60
            root.timerTotalMs = durMs
            root.timerRemainingMs = durMs
            root._lastTickMs = Date.now()
            root.timerRunning = true
        } else if (source === "pomo") {
            root.pomoSnoozeActive = true
            root._snoozedPomoTitle = prevTitle
            root._snoozedPomoBody = prevBody
            root.pomoTotalMs = durMs
            root.pomoRemainingMs = durMs
            root._lastTickMs = Date.now()
            root.pomoRunning = true
        } else if (source === "alarm") {
            root._alarmSnoozeTitle = prevTitle.length > 0 ? prevTitle : "Alarm"
            root._alarmSnoozeBody = prevBody
            root._alarmSnoozeDueMs = Date.now() + durMs
        }
    }

    function _notifyAndChime(title, body) {
        root._triggerAlarm("", title, body, false)
    }

    // --- Pomodoro Controls ---
    function _advancePomoPhase(notify) {
        let prevPhase = root.pomoPhase
        let nextPhase = "work"
        let nextCycle = root.pomoCycle

        if (prevPhase === "work") {
            if (root.pomoCycle >= root.pomoCyclesBeforeLong) {
                nextPhase = "longBreak"
            } else {
                nextPhase = "shortBreak"
            }
        } else {
            nextPhase = "work"
            if (prevPhase === "longBreak") {
                nextCycle = 1
            } else {
                nextCycle = root.pomoCycle + 1
            }
        }

        let durMs = root._pomoDurationMs(nextPhase)
        root.pomoPhase = nextPhase
        root.pomoCycle = nextCycle
        root.pomoTotalMs = durMs
        root.pomoRemainingMs = durMs

        if (notify) {
            root.pomoRunning = false
            let title = prevPhase === "work" ? "Focus session complete" : "Break is over"
            let body = "Next: " + root.pomoPhaseLabel(nextPhase)
                + " (" + root.formatCountdown(Math.round(durMs / 1000)) + ")"
            root._triggerAlarm("pomo", title, body, false)
        }
    }

    function startPomo() {
        if (root.pomoRemainingMs <= 0) {
            let dur = root._pomoDurationMs(root.pomoPhase)
            root.pomoTotalMs = dur
            root.pomoRemainingMs = dur
        }
        root._lastTickMs = Date.now()
        root.pomoRunning = true
    }

    function pausePomo() {
        root.pomoRunning = false
    }

    function resetPomo() {
        root.pomoRunning = false
        root.pomoSnoozeActive = false
        root._snoozedPomoTitle = ""
        root._snoozedPomoBody = ""
        root.pomoPhase = "work"
        root.pomoCycle = 1
        let dur = root._pomoDurationMs("work")
        root.pomoTotalMs = dur
        root.pomoRemainingMs = dur
    }

    function skipPomoPhase() {
        root.pomoSnoozeActive = false
        root._snoozedPomoTitle = ""
        root._snoozedPomoBody = ""
        root._advancePomoPhase(false)
        if (root.pomoRunning) {
            root._lastTickMs = Date.now()
        }
    }

    function setPomoConfig(workMin, shortMin, longMin, cycles) {
        root.pomoWorkMinutes = root._clampInt(workMin, 1, 180)
        root.pomoShortBreakMinutes = root._clampInt(shortMin, 1, 60)
        root.pomoLongBreakMinutes = root._clampInt(longMin, 1, 90)
        root.pomoCyclesBeforeLong = root._clampInt(cycles, 1, 12)

        if (root.pomoCycle > root.pomoCyclesBeforeLong) {
            root.pomoCycle = root.pomoCyclesBeforeLong
        }
        if (!root.pomoActive) {
            let dur = root._pomoDurationMs(root.pomoPhase)
            root.pomoTotalMs = dur
            root.pomoRemainingMs = dur
        }
    }

    // --- Timer Controls ---
    function _finishTimer() {
        let wasUntil = root.timerUntilActive
        let targetLabel = root.timerTargetText
        let wasSnooze = root._timerSnoozeActive
        let durSec = root.timerSetSeconds

        root.timerRunning = false
        root.timerUntilActive = false
        root.timerTargetMs = 0
        root._timerSnoozeActive = false

        let totalDur = durSec * 1000
        root.timerTotalMs = totalDur
        root.timerRemainingMs = totalDur

        let body = wasUntil && targetLabel.length > 0
            ? ("Reached " + targetLabel)
            : (root.formatCountdown(durSec) + " countdown complete")
        root._triggerAlarm("timer", "Timer finished", body, wasSnooze)
    }

    function startTimer(seconds) {
        root.timerUntilActive = false
        root.timerTargetMs = 0
        if (seconds !== undefined && Number(seconds) > 0) {
            root._timerSnoozeActive = false
            let clamped = root._clampInt(seconds, 1, 86399)
            root.timerSetSeconds = clamped
            root.timerTotalMs = clamped * 1000
            root.timerRemainingMs = clamped * 1000
        } else if (root.timerRemainingMs <= 0) {
            let total = root.timerSetSeconds * 1000
            root.timerTotalMs = total
            root.timerRemainingMs = total
        }
        root._lastTickMs = Date.now()
        root.timerRunning = true
    }

    function setTimerUntil(hour24, minute) {
        if (root.timerRunning) return
        let nowMs = Date.now()
        let targetMs = root._computeUntilTargetMs(hour24, minute)
        let diffMs = Math.max(1000, targetMs - nowMs)
        let sec = Math.max(1, Math.min(86400, Math.ceil(diffMs / 1000)))
        root._timerSnoozeActive = false
        root.timerTargetMs = targetMs
        root.timerUntilActive = true
        root.timerSetSeconds = sec
        root.timerTotalMs = diffMs
        root.timerRemainingMs = diffMs
    }

    function startTimerUntil(hour24, minute) {
        let nowMs = Date.now()
        let targetMs = root._computeUntilTargetMs(hour24, minute)
        let diffMs = Math.max(1000, targetMs - nowMs)
        let sec = Math.max(1, Math.min(86400, Math.ceil(diffMs / 1000)))
        root._timerSnoozeActive = false
        root.timerTargetMs = targetMs
        root.timerUntilActive = true
        root.timerSetSeconds = sec
        root.timerTotalMs = diffMs
        root.timerRemainingMs = diffMs
        root._lastTickMs = nowMs
        root.timerRunning = true
    }

    function pauseTimer() {
        root.timerRunning = false
        root.timerUntilActive = false
        root.timerTargetMs = 0
    }

    function resetTimer() {
        root.timerRunning = false
        root.timerUntilActive = false
        root.timerTargetMs = 0
        root._timerSnoozeActive = false
        let total = root.timerSetSeconds * 1000
        root.timerTotalMs = total
        root.timerRemainingMs = total
    }

    function setTimerDuration(seconds) {
        let clamped = root._clampInt(seconds, 1, 86399)
        root.timerSetSeconds = clamped
        root.timerUntilActive = false
        root.timerTargetMs = 0
        root._timerSnoozeActive = false
        if (!root.timerRunning) {
            root.timerTotalMs = clamped * 1000
            root.timerRemainingMs = clamped * 1000
        }
    }

    // --- Stopwatch Controls ---
    function startStopwatch() {
        root._lastTickMs = Date.now()
        root.stopwatchRunning = true
    }

    function pauseStopwatch() {
        root.stopwatchRunning = false
    }

    function resetStopwatch() {
        root.stopwatchRunning = false
        root.stopwatchElapsedMs = 0
        root._lastLapTotalMs = 0
        root.stopwatchLaps = []
    }

    function lapStopwatch() {
        if (root.stopwatchElapsedMs <= 0 && !root.stopwatchRunning) return
        let total = root.stopwatchElapsedMs
        let split = Math.max(0, total - root._lastLapTotalMs)
        root._lastLapTotalMs = total
        let entry = {
            index: root.stopwatchLaps.length + 1,
            lapMs: split,
            totalMs: total,
            lapText: root.formatStopwatch(split),
            totalText: root.formatStopwatch(total)
        }
        let next = root.stopwatchLaps.slice()
        next.unshift(entry)
        root.stopwatchLaps = next
    }

    // --- Saved Alarms & World Clocks ---
    Component.onCompleted: {
        loadClockStateProc.running = true
    }

    function _generateId(prefix) {
        return prefix + "-" + Date.now() + "-" + Math.floor(Math.random() * 100000)
    }

    function _normalizeRepeatDays(repeatDays) {
        if (!repeatDays || !repeatDays.length) return []
        let seen = {}
        let out = []
        for (let i = 0; i < repeatDays.length; i++) {
            let d = Math.round(Number(repeatDays[i]))
            if (!isNaN(d) && d >= 0 && d <= 6 && !seen[d]) {
                seen[d] = true
                out.push(d)
            }
        }
        out.sort(function(a, b) { return a - b })
        return out
    }

    function formatTime12(hour24, minute) {
        let h = root._clampInt(hour24, 0, 23)
        let m = root._clampInt(minute, 0, 59)
        let suffix = h >= 12 ? "PM" : "AM"
        let h12 = h % 12
        if (h12 === 0) h12 = 12
        return h12 + ":" + root._pad2(m) + " " + suffix
    }

    function alarmRepeatSummary(repeatDays) {
        let days = root._normalizeRepeatDays(repeatDays)
        if (days.length === 0) return "Once"
        if (days.length === 7) return "Daily"
        if (days.length === 5 && days[0] === 1 && days[1] === 2 && days[2] === 3 && days[3] === 4 && days[4] === 5) {
            return "Weekdays"
        }
        if (days.length === 2 && days[0] === 0 && days[1] === 6) {
            return "Weekends"
        }
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let labels = []
        for (let i = 0; i < days.length; i++) {
            labels.push(names[days[i]])
        }
        return labels.join(", ")
    }

    function addAlarm(label, hour24, minute, repeatDays) {
        let id = root._generateId("alarm")
        let entry = {
            id: id,
            label: label !== undefined && label !== null ? String(label).trim() : "",
            hour24: root._clampInt(hour24, 0, 23),
            minute: root._clampInt(minute, 0, 59),
            enabled: true,
            repeatDays: root._normalizeRepeatDays(repeatDays)
        }
        let next = root.alarms.slice()
        next.push(entry)
        root.alarms = next
        root._saveClockState()
        return id
    }

    function updateAlarm(id, label, hour24, minute, repeatDays, enabled) {
        let next = root.alarms.slice()
        let found = false
        for (let i = 0; i < next.length; i++) {
            if (next[i] && next[i].id === id) {
                next[i] = {
                    id: id,
                    label: label !== undefined && label !== null ? String(label).trim() : "",
                    hour24: root._clampInt(hour24, 0, 23),
                    minute: root._clampInt(minute, 0, 59),
                    enabled: enabled !== undefined ? Boolean(enabled) : Boolean(next[i].enabled),
                    repeatDays: root._normalizeRepeatDays(repeatDays)
                }
                found = true
                break
            }
        }
        if (found) {
            root.alarms = next
            root._saveClockState()
        }
    }

    function toggleAlarm(id) {
        let next = root.alarms.slice()
        let found = false
        for (let i = 0; i < next.length; i++) {
            if (next[i] && next[i].id === id) {
                next[i] = {
                    id: next[i].id,
                    label: next[i].label,
                    hour24: next[i].hour24,
                    minute: next[i].minute,
                    enabled: !next[i].enabled,
                    repeatDays: root._normalizeRepeatDays(next[i].repeatDays)
                }
                found = true
                break
            }
        }
        if (found) {
            root.alarms = next
            root._saveClockState()
        }
    }

    function removeAlarm(id) {
        let next = []
        let changed = false
        for (let i = 0; i < root.alarms.length; i++) {
            if (root.alarms[i] && root.alarms[i].id === id) {
                changed = true
            } else {
                next.push(root.alarms[i])
            }
        }
        if (changed) {
            root.alarms = next
            root._saveClockState()
        }
    }

    function _defaultWorldClocks() {
        return [
            { id: "wc-utc", label: "UTC", timeZone: "Etc/UTC" },
            { id: "wc-ny", label: "New York", timeZone: "America/New_York" },
            { id: "wc-lon", label: "London", timeZone: "Europe/London" },
            { id: "wc-tyo", label: "Tokyo", timeZone: "Asia/Tokyo" }
        ]
    }

    function getWorldClockInfo(timeZone) {
        if (!timeZone || !root._worldClockTimes) return null
        return root._worldClockTimes[timeZone] || null
    }

    function addWorldClock(label, timeZone) {
        let cleanLabel = label !== undefined && label !== null ? String(label).trim() : ""
        let cleanTz = timeZone !== undefined && timeZone !== null ? String(timeZone).trim() : ""
        if (cleanLabel.length === 0 || cleanTz.length === 0) return ""
        let id = root._generateId("wc")
        let next = root.worldClocks.slice()
        next.push({
            id: id,
            label: cleanLabel,
            timeZone: cleanTz
        })
        root.worldClocks = next
        root._saveClockState()
        root.refreshWorldClocks()
        return id
    }

    function removeWorldClock(id) {
        let next = []
        let changed = false
        for (let i = 0; i < root.worldClocks.length; i++) {
            if (root.worldClocks[i] && root.worldClocks[i].id === id) {
                changed = true
            } else {
                next.push(root.worldClocks[i])
            }
        }
        if (changed) {
            root.worldClocks = next
            root._saveClockState()
            root.refreshWorldClocks()
        }
    }

    function refreshWorldClocks() {
        let seen = {}
        let zones = []
        for (let i = 0; i < root.worldClocks.length; i++) {
            let wc = root.worldClocks[i]
            if (wc && wc.timeZone && !seen[wc.timeZone]) {
                seen[wc.timeZone] = true
                zones.push(wc.timeZone)
            }
        }
        if (zones.length === 0) {
            root._worldClockTimes = ({})
            return
        }
        if (worldClockProc.running) {
            root._pendingWorldClockRefresh = true
            return
        }
        root._pendingWorldClockRefresh = false
        worldClockProc.command = [
            "python3", "-c",
            "import json, re, sys\n" +
            "from datetime import datetime, timedelta, timezone\n" +
            "from zoneinfo import ZoneInfo\n" +
            "gmt_re = re.compile(r'^(?:GMT|UTC)([+-]?\\d+(?:\\.\\d+)?)$', re.IGNORECASE)\n" +
            "zones = json.loads(sys.argv[1])\n" +
            "now_local = datetime.now().astimezone()\n" +
            "local_offset = now_local.utcoffset()\n" +
            "local_date = now_local.date()\n" +
            "out = {}\n" +
            "for z in zones:\n" +
            "    try:\n" +
            "        m = gmt_re.match(z.strip())\n" +
            "        if m:\n" +
            "            offset_hours = float(m.group(1))\n" +
            "            if offset_hours < -12.0 or offset_hours > 14.0:\n" +
            "                raise ValueError('offset out of range')\n" +
            "            tz = timezone(timedelta(hours=offset_hours))\n" +
            "        else:\n" +
            "            tz = ZoneInfo(z)\n" +
            "        dt = now_local.astimezone(tz)\n" +
            "        h24 = dt.hour\n" +
            "        suffix = 'PM' if h24 >= 12 else 'AM'\n" +
            "        h12 = h24 % 12 or 12\n" +
            "        time12 = f'{h12}:{dt.minute:02d} {suffix}'\n" +
            "        date_text = dt.strftime('%a, %b ') + str(dt.day)\n" +
            "        delta_days = (dt.date() - local_date).days\n" +
            "        if delta_days == 1: day_delta = 'Tomorrow'\n" +
            "        elif delta_days == -1: day_delta = 'Yesterday'\n" +
            "        elif delta_days > 1: day_delta = f'+{delta_days}d'\n" +
            "        elif delta_days < -1: day_delta = f'{delta_days}d'\n" +
            "        else: day_delta = ''\n" +
            "        diff_min = int(round((dt.utcoffset() - local_offset).total_seconds() / 60))\n" +
            "        if diff_min == 0: offset_text = 'Same'\n" +
            "        else:\n" +
            "            sign = '+' if diff_min > 0 else '-'\n" +
            "            hh, mm = divmod(abs(diff_min), 60)\n" +
            "            offset_text = f'{sign}{hh}h{mm:02d}m' if mm else f'{sign}{hh}h'\n" +
            "        out[z] = {'time12': time12, 'dateText': date_text, 'dayDelta': day_delta, 'offsetText': offset_text}\n" +
            "    except Exception:\n" +
            "        out[z] = {'time12': '--:--', 'dateText': 'Invalid TZ', 'dayDelta': '', 'offsetText': ''}\n" +
            "print(json.dumps(out))",
            JSON.stringify(zones)
        ]
        worldClockProc.running = true
    }

    function _saveClockState() {
        if (saveClockStateProc.running) {
            root._pendingClockStateSave = true
            return
        }
        root._pendingClockStateSave = false
        let payload = JSON.stringify({
            alarms: root.alarms,
            worldClocks: root.worldClocks
        })
        saveClockStateProc.command = [
            "python3", "-c",
            "import os, sys\n" +
            "p = os.path.expanduser('~/.local/state/quickshell/clock_state.json')\n" +
            "os.makedirs(os.path.dirname(p), exist_ok=True)\n" +
            "with open(p, 'w', encoding='utf-8') as f:\n" +
            "    f.write(sys.argv[1])",
            payload
        ]
        saveClockStateProc.running = true
    }

    function _currentMinuteKey(nowDate) {
        return nowDate.getFullYear() + "-" + nowDate.getMonth() + "-" + nowDate.getDate()
            + " " + nowDate.getHours() + ":" + nowDate.getMinutes()
    }

    function _checkAlarmsForNow(nowDate) {
        let h = nowDate.getHours()
        let m = nowDate.getMinutes()
        let dow = nowDate.getDay()
        let next = root.alarms.slice()
        let changed = false

        for (let i = 0; i < next.length; i++) {
            let alarm = next[i]
            if (!alarm || !alarm.enabled) continue
            if (alarm.hour24 !== h || alarm.minute !== m) continue
            let days = root._normalizeRepeatDays(alarm.repeatDays)
            if (days.length > 0 && days.indexOf(dow) === -1) continue

            let title = alarm.label && String(alarm.label).trim().length > 0
                ? String(alarm.label).trim()
                : "Alarm"
            let body = root.formatTime12(alarm.hour24, alarm.minute)
                + (days.length > 0 ? (" · " + root.alarmRepeatSummary(days)) : "")
            root._triggerAlarm("alarm", title, body, false)

            if (days.length === 0) {
                next[i] = {
                    id: alarm.id,
                    label: alarm.label,
                    hour24: alarm.hour24,
                    minute: alarm.minute,
                    enabled: false,
                    repeatDays: []
                }
                changed = true
            }
        }

        if (changed) {
            root.alarms = next
            root._saveClockState()
        }
    }

    Timer {
        id: clockCheckTimer
        interval: 1000
        repeat: true
        running: true

        onTriggered: {
            let nowMs = Date.now()
            root.worldClockNowMs = nowMs

            if (root._alarmSnoozeDueMs > 0 && nowMs >= root._alarmSnoozeDueMs) {
                let sTitle = root._alarmSnoozeTitle.length > 0 ? root._alarmSnoozeTitle : "Alarm"
                let sBody = root._alarmSnoozeBody
                root._alarmSnoozeDueMs = 0
                root._alarmSnoozeTitle = ""
                root._alarmSnoozeBody = ""
                root._triggerAlarm("alarm", sTitle, sBody, true)
            }

            if (!root._stateLoaded) return

            let nowDate = new Date(nowMs)
            let key = root._currentMinuteKey(nowDate)
            if (key !== root._lastAlarmMinuteKey) {
                root._lastAlarmMinuteKey = key
                root._checkAlarmsForNow(nowDate)
                if (root.worldClocks.length > 0) {
                    root.refreshWorldClocks()
                }
            }
        }
    }

    Process {
        id: worldClockProc
        command: []
        running: false
        stdout: SplitParser {
            onRead: line => {
                let raw = line.trim()
                if (!raw) return
                try {
                    root._worldClockTimes = JSON.parse(raw)
                } catch (e) {
                    console.warn("TimerService: failed to parse worldClockTimes:", e)
                }
            }
        }
        onExited: {
            if (root._pendingWorldClockRefresh) {
                root._pendingWorldClockRefresh = false
                root.refreshWorldClocks()
            }
        }
    }

    Process {
        id: loadClockStateProc
        command: [
            "python3", "-c",
            "import json, os\n" +
            "p = os.path.expanduser('~/.local/state/quickshell/clock_state.json')\n" +
            "if not os.path.exists(p):\n" +
            "    print(json.dumps({'exists': False}))\n" +
            "else:\n" +
            "    try:\n" +
            "        with open(p, 'r', encoding='utf-8') as f:\n" +
            "            d = json.load(f)\n" +
            "        print(json.dumps({'exists': True, 'alarms': d.get('alarms', []), 'worldClocks': d.get('worldClocks', [])}))\n" +
            "    except Exception:\n" +
            "        print(json.dumps({'exists': False}))"
        ]
        running: false
        stdout: SplitParser {
            onRead: line => {
                let raw = line.trim()
                if (!raw) return
                try {
                    let parsed = JSON.parse(raw)
                    if (parsed && parsed.exists) {
                        root.alarms = Array.isArray(parsed.alarms) ? parsed.alarms : []
                        root.worldClocks = Array.isArray(parsed.worldClocks) ? parsed.worldClocks : []
                    } else {
                        root.alarms = []
                        root.worldClocks = root._defaultWorldClocks()
                    }
                } catch (e) {
                    root.alarms = []
                    root.worldClocks = root._defaultWorldClocks()
                }
                root._lastAlarmMinuteKey = root._currentMinuteKey(new Date())
                root._stateLoaded = true
                root.refreshWorldClocks()
            }
        }
        onExited: {
            if (!root._stateLoaded) {
                root.alarms = []
                root.worldClocks = root._defaultWorldClocks()
                root._lastAlarmMinuteKey = root._currentMinuteKey(new Date())
                root._stateLoaded = true
                root.refreshWorldClocks()
            }
        }
    }

    Process {
        id: saveClockStateProc
        command: []
        running: false
        onExited: {
            if (root._pendingClockStateSave) {
                root._pendingClockStateSave = false
                root._saveClockState()
            }
        }
    }
}
