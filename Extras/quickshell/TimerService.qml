import Quickshell
import QtQuick

Item {
    id: root
    visible: false

    // Notification / sound config
    property bool soundEnabled: true
    property string alarmSound: "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"
    property string completionSound: "/usr/share/sounds/freedesktop/stereo/complete.oga"
    property string fallbackSound: "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga"

    // --- Alarm & Snooze State ---
    property bool alarmRinging: false
    property string alarmSource: "" // "" | "pomo" | "timer"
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

    Timer {
        id: alarmSoundTimer
        interval: Math.max(1000, root.alarmRepeatIntervalMs)
        repeat: true
        running: root.alarmRinging
            && root.alarmRepeatSound
            && root.soundEnabled
            && !root._alarmSoundCapped

        onTriggered: {
            if (root.alarmStartedAtMs > 0
                && (Date.now() - root.alarmStartedAtMs) >= root._alarmSoundMaxDurationMs) {
                root._alarmSoundCapped = true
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

    function _playAlarmSound() {
        if (!root.soundEnabled) return
        let snd = root.alarmSound && root.alarmSound.length > 0
            ? root.alarmSound
            : (root.completionSound && root.completionSound.length > 0
                ? root.completionSound
                : root.fallbackSound)
        Quickshell.execDetached(["pw-play", snd])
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
        alarmSoundTimer.stop()
    }

    function snoozeAlarm(minutes) {
        let source = root.alarmSource
        if (source !== "timer" && source !== "pomo") {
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
}
