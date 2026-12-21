import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import QtQuick

QtObject {
    id: sounds

    property bool enabled: true
    property string powerPlugSound: "/usr/share/sounds/ocean/stereo/power-plug.oga"
    property string powerUnplugSound: "/usr/share/sounds/ocean/stereo/power-unplug.oga"
    property string usbAddSound: "/usr/share/sounds/ocean/stereo/device-added.oga"
    property string usbRemoveSound: "/usr/share/sounds/ocean/stereo/device-removed.oga"

    // Guard against firing chimes during Quickshell startup/reload
    property bool ready: false
    property bool lastOnBattery: UPower.onBattery
    property double lastUsbAddMs: 0
    property double lastUsbRemoveMs: 0

    property Timer readyTimer: Timer {
        interval: 1500
        running: true
        repeat: false
        onTriggered: {
            sounds.lastOnBattery = UPower.onBattery
            sounds.ready = true
        }
    }

    function play(path) {
        if (!sounds.enabled || !path) return
        Quickshell.execDetached(["pw-play", path])
    }

    // --- Charger plug / unplug via UPower.onBattery ---
    property Connections upowerConn: Connections {
        target: UPower
        function onOnBatteryChanged() {
            let nowOnBattery = UPower.onBattery
            if (!sounds.ready) {
                sounds.lastOnBattery = nowOnBattery
                return
            }
            if (nowOnBattery !== sounds.lastOnBattery) {
                sounds.lastOnBattery = nowOnBattery
                if (nowOnBattery) {
                    sounds.play(sounds.powerUnplugSound)
                } else {
                    sounds.play(sounds.powerPlugSound)
                }
            }
        }
    }

    // --- USB device plug / unplug via udevadm (filtered to usb_device) ---
    property Process usbMonitor: Process {
        command: ["stdbuf", "-oL", "udevadm", "monitor", "--udev", "-s", "usb/usb_device"]
        running: sounds.enabled
        stdout: SplitParser {
            onRead: line => {
                if (!sounds.ready) return
                let s = line.trim()
                // Lines look like: "UDEV  [12345.678901] add      /devices/... (usb)"
                if (s.indexOf("UDEV") !== 0) return
                let now = Date.now()
                if (s.indexOf(" add ") !== -1 || s.indexOf("\tadd\t") !== -1) {
                    if (now - sounds.lastUsbAddMs > 300) {
                        sounds.lastUsbAddMs = now
                        sounds.play(sounds.usbAddSound)
                    }
                } else if (s.indexOf(" remove ") !== -1 || s.indexOf("\tremove\t") !== -1) {
                    if (now - sounds.lastUsbRemoveMs > 300) {
                        sounds.lastUsbRemoveMs = now
                        sounds.play(sounds.usbRemoveSound)
                    }
                }
            }
        }
    }
}
