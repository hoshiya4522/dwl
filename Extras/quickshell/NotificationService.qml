import Quickshell
import Quickshell.Services.Notifications
import QtQuick

Item {
    id: root
    visible: false

    // Public API
    property bool dnd: false
    property int unreadCount: 0
    readonly property int historyCount: history.length
    property var activePopups: []
    property var history: []

    // Configuration
    property int maxHistory: 100
    property int maxPopups: 5
    property int defaultTimeoutMs: 5000
    property bool soundEnabled: true
    property string notificationSound: "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga"

    // Internal map from String(notification.id) -> live Notification object
    property var _liveNotifications: ({})

    NotificationServer {
        id: server
        keepOnReload: true
        persistenceSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        actionsSupported: true
        imageSupported: true

        onNotification: notification => root._handleNotification(notification)
    }

    Timer {
        id: expireTimer
        interval: 250
        repeat: true
        running: root.activePopups.length > 0
        onTriggered: {
            let now = Date.now()
            let remaining = []
            let changed = false
            for (let i = 0; i < root.activePopups.length; i++) {
                let item = root.activePopups[i]
                if (item.expiresAt > 0 && now >= item.expiresAt) {
                    changed = true
                } else {
                    remaining.push(item)
                }
            }
            if (changed) {
                root.activePopups = remaining
            }
        }
    }

    function _resolveTimeoutMs(notification) {
        if (notification.expireTimeout > 0) {
            return Math.round(notification.expireTimeout * 1000)
        }
        // Keep critical notifications visible until manually dismissed
        if (notification.urgency === NotificationUrgency.Critical) {
            return 0
        }
        return root.defaultTimeoutMs
    }

    function _snapshotNotification(notification) {
        let now = Date.now()
        let timeoutMs = root._resolveTimeoutMs(notification)
        let actionsList = []
        if (notification.actions) {
            for (let i = 0; i < notification.actions.length; i++) {
                let act = notification.actions[i]
                if (act) {
                    actionsList.push({
                        identifier: String(act.identifier || ""),
                        text: String(act.text || "")
                    })
                }
            }
        }
        return {
            id: notification.id,
            appName: String(notification.appName || ""),
            appIcon: String(notification.appIcon || ""),
            summary: String(notification.summary || ""),
            body: String(notification.body || ""),
            image: String(notification.image || ""),
            urgency: notification.urgency,
            timestamp: now,
            timeoutMs: timeoutMs,
            expiresAt: timeoutMs > 0 ? now + timeoutMs : 0,
            isPersistent: timeoutMs <= 0,
            actions: actionsList,
            canAct: actionsList.length > 0,
            isRead: false
        }
    }

    function _handleNotification(notification) {
        if (!notification) return

        notification.tracked = true
        let key = String(notification.id)
        let liveMap = root._liveNotifications
        liveMap[key] = notification
        root._liveNotifications = liveMap

        let snap = root._snapshotNotification(notification)

        // Listen for close events to clean up live reference and close popup
        let notifId = notification.id
        notification.closed.connect(function(reason) {
            root._handleClosed(notifId)
        })

        // Update history (replace if same id exists, otherwise prepend)
        let nextHistory = root.history.filter(item => item.id !== notifId)
        nextHistory.unshift(snap)
        if (nextHistory.length > root.maxHistory) {
            let trimmed = nextHistory.slice(root.maxHistory)
            nextHistory = nextHistory.slice(0, root.maxHistory)
            for (let i = 0; i < trimmed.length; i++) {
                root._releaseLive(trimmed[i].id, false)
            }
        }
        root.history = nextHistory
        root.unreadCount += 1

        // Show live popup and play sound unless Do Not Disturb is active
        if (!root.dnd) {
            let nextPopups = root.activePopups.filter(item => item.id !== notifId)
            nextPopups.unshift(snap)
            if (nextPopups.length > root.maxPopups) {
                nextPopups = nextPopups.slice(0, root.maxPopups)
            }
            root.activePopups = nextPopups
            root.playNotificationSound()
        }
    }

    function _handleClosed(id) {
        let key = String(id)
        if (root._liveNotifications[key] !== undefined) {
            delete root._liveNotifications[key]
        }

        // Remove live popup if still shown
        let nextPopups = root.activePopups.filter(item => item.id !== id)
        if (nextPopups.length !== root.activePopups.length) {
            root.activePopups = nextPopups
        }

        // Mark history snapshot as non-actionable so stale actions aren't shown
        let updated = false
        let nextHistory = root.history.map(item => {
            if (item.id === id && item.canAct) {
                updated = true
                return Object.assign({}, item, { canAct: false })
            }
            return item
        })
        if (updated) {
            root.history = nextHistory
        }
    }

    function _releaseLive(id, dismiss) {
        let key = String(id)
        let live = root._liveNotifications[key]
        if (live) {
            delete root._liveNotifications[key]
            try {
                if (dismiss) {
                    live.dismiss()
                } else {
                    live.tracked = false
                }
            } catch (e) {
                // Notification may already be destroyed
            }
        }
    }

    function toggleDnd() {
        root.dnd = !root.dnd
        if (root.dnd) {
            root.activePopups = []
        }
    }

    function markAllRead() {
        root.unreadCount = 0
        if (root.history.length === 0) return
        let changed = false
        let nextHistory = root.history.map(item => {
            if (!item.isRead) {
                changed = true
                return Object.assign({}, item, { isRead: true })
            }
            return item
        })
        if (changed) {
            root.history = nextHistory
        }
    }

    function playNotificationSound() {
        if (root.dnd || !root.soundEnabled) return
        if (!root.notificationSound || root.notificationSound.length === 0) return
        Quickshell.execDetached(["pw-play", root.notificationSound])
    }

    function dismissPopup(id) {
        let nextPopups = root.activePopups.filter(item => item.id !== id)
        if (nextPopups.length !== root.activePopups.length) {
            root.activePopups = nextPopups
        }
    }

    function dismissAllPopups() {
        if (root.activePopups.length > 0) {
            root.activePopups = []
        }
    }

    function removeHistoryItem(id) {
        root.dismissPopup(id)
        let nextHistory = root.history.filter(item => item.id !== id)
        root.history = nextHistory
        root._releaseLive(id, true)
        if (root.unreadCount > root.history.length) {
            root.unreadCount = root.history.length
        }
    }

    function clearHistory() {
        let keys = Object.keys(root._liveNotifications)
        for (let i = 0; i < keys.length; i++) {
            let live = root._liveNotifications[keys[i]]
            if (live) {
                try {
                    live.dismiss()
                } catch (e) {
                    // Ignore already-closed objects
                }
            }
        }
        root._liveNotifications = ({})
        root.activePopups = []
        root.history = []
        root.unreadCount = 0
    }

    function invokeAction(id, actionIdentifier) {
        let key = String(id)
        let live = root._liveNotifications[key]
        if (live && live.actions) {
            for (let i = 0; i < live.actions.length; i++) {
                let act = live.actions[i]
                if (act && act.identifier === actionIdentifier) {
                    act.invoke()
                    if (!live.resident) {
                        root.dismissPopup(id)
                    }
                    return
                }
            }
        }
    }
}
