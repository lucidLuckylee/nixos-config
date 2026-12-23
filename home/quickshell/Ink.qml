// What the menus are drawn with: flat on the pane, the bar's amber for what
// they hold and the accent for what is current or switched on.

pragma Singleton

import Quickshell
import QtQuick

Singleton {
    readonly property color paper: Qt.alpha(Theme.background, 0.35)
    readonly property color text: Theme.warm
    readonly property color mark: Theme.primary
    readonly property color marked: Theme.background
}
