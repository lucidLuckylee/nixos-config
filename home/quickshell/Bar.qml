// One masked layer surface over the whole screen for the bar, its menus and
// the frame of the stage.

import Quickshell
import Quickshell.Wayland
import Quickshell.I3
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

PanelWindow {
    id: bar

    property var modelData
    screen: modelData

    property string openMenu: ""
    property string shown: ""
    // A click on a pill has set the stage: its menu stays until a click
    // elsewhere, which the bar catches meanwhile.
    property bool staged: false
    // Zoomed out, the windows stand back inside a frame (Mode.qml).
    readonly property bool framed: Mode.zoomedOut
    signal pillHover(string name, bool hovered)
    signal pillActivated(string name)
    // What takes the stage down again: a click outside the bar and its menu,
    // Escape or a Sway binding.
    signal dismissed()

    readonly property alias shapeHovered: surface.hovered
    readonly property alias pointerPressed: surface.pressed
    // A menu that is taking typed input, like a Wi-Fi password; it stays open meanwhile.
    readonly property string typingMenu: chrome.typingMenu

    readonly property int barHeight: 28

    // Sway's binding mode, such as "resize"; "default" outside any mode.
    property string swayMode: "default"
    // The mode's name stays on its pill while that folds away.
    property string modeLabel: ""
    onSwayModeChanged: if (swayMode !== "default") modeLabel = swayMode
    I3IpcListener {
        subscriptions: ["mode"]
        onIpcEvent: event => {
            if (event.type === "mode") bar.swayMode = JSON.parse(event.data).change;
        }
    }

    readonly property bool launching:
        Launcher.open && modelData !== undefined && Launcher.screen === modelData.name
    // Where clicks reach the launcher rather than closing it.
    readonly property rect launcherRect: launching
        ? Qt.rect(launcher.x, 0, launcher.width, barHeight) : Qt.rect(0, 0, 0, 0)

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    // Reserve keeps the room for the strip and the frame; this surface only draws.
    exclusionMode: ExclusionMode.Ignore
    // What the windows are kept clear of at the sides and the bottom.
    readonly property int edges: framed ? chrome.edge : 0

    // Claim input only over the strip and the visible menu, leaving the
    // desktop usable. On the stage the whole screen is claimed: the next click
    // anywhere else closes the menu instead of reaching a window.
    mask: Region {
        x: 0
        y: 0
        width: bar.width
        height: bar.staged ? bar.height : bar.barHeight

        Region {
            intersection: Intersection.Combine

            x: chrome.boxX
            y: bar.barHeight
            width: chrome.boxWidth
            height: chrome.boxHeight

            bottomLeftRadius: chrome.boxRadius
            bottomRightRadius: chrome.boxRadius
        }
    }

    color: "transparent"
    WlrLayershell.namespace: "holo-bar"

    // The controls share an ancestor for reliable hover and gesture tracking.
    MenuSurface {
        id: surface
        anchors.fill: parent
        // From a menu's text field, which has the keyboard while it is up.
        Keys.onEscapePressed: bar.dismissed()
    }

    // Hold the keyboard on the stage and while a prompt or the launcher is
    // up. Sway takes a keyboard that is only lent (OnDemand) back whenever a
    // layer surface changes, as the frame's do.
    WlrLayershell.keyboardFocus: staged || openMenu === "pinentry" || typingMenu !== "" || launching
        ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Item {
        id: keys
        parent: surface
        focus: true
        // The open menu has the keys first; Escape it has no use for closes it.
        Keys.onPressed: event => {
            const page = chrome.currentPage;
            if (bar.openMenu !== "" && page && page.key(event)) event.accepted = true;
            else if (event.key === Qt.Key_Escape) {
                bar.dismissed();
                event.accepted = true;
            }
        }
    }

    // Under everything: a press that is neither on the strip nor in the menu.
    MouseArea {
        parent: surface
        z: -2
        anchors.fill: parent
        enabled: bar.staged
        acceptedButtons: Qt.AllButtons
        onPressed: event => {
            const inMenu = event.x >= chrome.boxX && event.x < chrome.boxX + chrome.boxWidth
                && event.y < bar.barHeight + chrome.boxHeight;
            if (event.y >= bar.barHeight && !inMenu) bar.dismissed();
        }
    }

    I3IpcListener {
        subscriptions: ["workspace", "binding"]
        onIpcEvent: event => {
            const data = JSON.parse(event.data);
            const change = event.type === "workspace" ? data.change : "";
            // The binding that opens a menu is left to the toggle it runs.
            const other = event.type === "binding" && !data.binding.command.includes("mail-toggle");
            if (bar.staged && (other || change === "focus")) bar.dismissed();
            // A reload of Sway's config puts its default gaps back, so a
            // workspace made after one would have none.
            if (change === "init" || change === "reload") bar.dress(bar.framed);
        }
    }

    // The windows jump into the frame, which Sway cannot animate, while the
    // frame grows around them.
    property real stage: framed ? 1 : 0
    Behavior on stage {
        id: staging
        Anim { motion: staging.targetValue > 0 ? Motion.spatial : Motion.standard }
    }

    // The windows' own gaps, with which SwayFX rounds their corners.
    // The first form is for workspaces yet to come, the second for those there are.
    function dress(on) {
        const gap = on ? chrome.gap : 0;
        I3.dispatch("gaps inner " + gap);
        I3.dispatch("gaps inner all set " + gap);
    }
    onStagedChanged: if (staged) keys.forceActiveFocus()
    onFramedChanged: dress(framed)
    // A bar that was restarted inside the frame left them set.
    Component.onCompleted: dress(framed)

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    Chrome {
        id: chrome
        parent: surface
        anchors.fill: parent

        barHeight: bar.barHeight
        stage: bar.stage
        open: bar.openMenu !== ""
        current: bar.shown

        pills: cluster

        ControlMenu { window: chrome }
        CalendarMenu { window: chrome }
        AgentsMenu { window: chrome }
        MailMenu { window: chrome }
        PinentryMenu { window: chrome }
    }

    Item {
        id: strip
        parent: surface
        // Reparenting does not preserve declaration order, so the strip must
        // stack above the chrome explicitly or its panel paints over the pills.
        z: 1

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: bar.barHeight

        Workspaces {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            monitor: bar.modelData ? bar.modelData.name : ""
        }

        LauncherField {
            id: launcher
            x: Math.round(parent.width / 5)
            width: cluster.x - x - Tokens.spacing.medium
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            active: bar.launching
        }

        RowLayout {
            id: cluster
            anchors.right: parent.right
            // Match the menu frame so the rightmost indicator lines up with its pill.
            anchors.rightMargin: Tokens.spacing.medium
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            spacing: Tokens.spacing.extraSmall

            // Anchors the passphrase prompt; shown only while it is open or closing.
            StatusPill {
                menu: "pinentry"
                shown: bar.openMenu === "pinentry"
                    || (bar.shown === "pinentry" && chrome.reveal > 0.01)

                glyph: String.fromCodePoint(0xf033e)  // md-lock
                label: "passphrase"
            }

            // Shown while a Sway mode like resize is on; click leaves it.
            StatusPill {
                shown: bar.swayMode !== "default"
                clickable: true
                active: true
                onActivated: I3.dispatch("mode default")

                glyph: String.fromCodePoint(0xf0a68)  // md-resize
                label: bar.modeLabel
            }

            // One mark per Pi session; hidden while there are none.
            StatusPill {
                id: sessions

                menu: "agents"
                shown: Agents.sessions.length > 0
                    || (bar.shown === "agents" && chrome.reveal > 0.01)
                onHoverChanged: hovered => bar.pillHover(menu, hovered)
                onActivated: bar.pillActivated(menu)

                glyph: String.fromCodePoint(0xf03ff)  // md-pi

                Row {
                    spacing: 2

                    Repeater {
                        model: Agents.sessions

                        // A session that waits for an answer has an urgent workspace's colour.
                        Item {
                            id: mark

                            required property var modelData
                            readonly property string status: modelData.state
                            readonly property bool lit: status === "waiting"

                            // Whole pixels keep the glyphs sharp.
                            implicitWidth: Math.ceil(glyph.implicitWidth) + Tokens.spacing.small
                            implicitHeight: bar.barHeight

                            Icon {
                                id: glyph
                                anchors.centerIn: parent
                                text: Agents.glyph(mark.status)
                                color: mark.lit || mark.status === "error" ? Theme.hot
                                    : mark.status === "working" ? Theme.primary : Theme.warm
                                opacity: mark.status === "working" ? Agents.beat
                                    : mark.status === "done" || mark.status === "idle" ? 0.75 : 1
                            }
                        }
                    }
                }
            }

            StatusPill {
                menu: "mail"
                onHoverChanged: hovered => bar.pillHover(menu, hovered)
                onActivated: bar.pillActivated(menu)

                glyph: String.fromCodePoint(Mail.unseen > 0 ? 0xf01ee : 0xf01f0)  // md-email / md-email-outline
                label: Mail.unseen > 0 ? String(Mail.unseen) : ""
                alert: Mail.failed
                tint: Theme.hot
            }

            // Everything about the machine in one pill, which opens the control
            // panel. Its icons move only under the pointer or while the panel
            // is open: anything that moves all the time redraws the whole bar.
            StatusPill {
                id: control

                menu: "control"
                onHoverChanged: hovered => bar.pillHover(menu, hovered)
                onActivated: bar.pillActivated(menu)

                readonly property bool awake: lit || hovered
                readonly property bool low: Status.batteryLevel < 0.2 && !Status.charging

                HudIcon {
                    kind: "signal"
                    size: 16
                    value: Status.wifiNetwork ? Status.strength(Status.wifiNetwork) : 0
                    tint: control.tone
                    running: control.awake
                }
                HudIcon {
                    kind: "bluetooth"
                    size: 16
                    live: Status.btLive
                    tint: control.tone
                    running: control.awake && Status.btConnected !== null
                }
                HudIcon {
                    kind: "speaker"
                    size: 16
                    value: Status.audio === null || Status.audio.muted ? 0 : 1
                    tint: control.tone
                    running: control.awake
                }
                // Screens kept awake show here, since that is easy to forget.
                HudIcon {
                    visible: AlwaysOn.active
                    kind: "eye"
                    size: 16
                    tint: control.lit ? control.tone : Theme.primary
                    running: control.awake
                }
                Liquid {
                    visible: Status.hasBattery
                    implicitWidth: 9
                    implicitHeight: 15
                    radius: 2
                    upright: true
                    level: Status.batteryLevel
                    stir: Status.charging ? 0.6 : 0
                    tint: control.low ? Theme.hot : control.tone
                    running: control.awake
                }
                Label {
                    visible: Status.hasBattery
                    text: Math.round(Status.batteryLevel * 100) + "%"
                    color: control.low ? Theme.hot : control.tone
                }
            }

            StatusPill {
                menu: "clock"
                onHoverChanged: hovered => bar.pillHover(menu, hovered)
                onActivated: bar.pillActivated(menu)

                label: Qt.formatDateTime(clock.date, "dd.MM. HH:mm")
            }
        }
    }
}
