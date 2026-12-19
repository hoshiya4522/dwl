pragma Singleton
import QtQuick

// Central theme & typography tokens for Quickshell.
// Edit the values below to resize text and bar spacing across all components.
QtObject {
    // Font family (leave empty to use the system default)
    readonly property string fontFamily: ""

    // Top bar height (px) — balanced so the 2-line clock + progress border still has clean padding
    readonly property int barHeight: 38

    // Core font scale (px) — tweak freely and reload Quickshell
    readonly property int fontSize: 12            // Primary UI text, labels, buttons, window title
    readonly property int fontSizeSecondary: 10   // Subtitles, dates, body text, metadata
    readonly property int fontSizeSmall: 9        // Badges, compact tags, weekday headers
    readonly property int fontSizeTitle: 12       // Bar clock time, section/popup headings
    readonly property int fontSizeDisplay: 24     // Big countdown digits, calendar popup time
    readonly property int fontSizeIcon: 14        // Bar & button Nerd Font icons
}
