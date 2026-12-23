// One masked layer surface over the whole screen for the bar, its menus and
// the frame of the stage.

import Quickshell
import Quickshell.Wayland
import Quickshell.I3
import Quickshell.Io
import Quickshell.Services.UPower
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

    property string diskFree: "--"

    Process {
        id: df
        command: [Paths.diskFree]
        running: true
        stdout: SplitParser {
            onRead: line => bar.diskFree = line.trim()
        }
    }

    Timer {
        interval: 60000
        repeat: true
        running: true
        onTriggered: df.running = true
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

        ModesMenu { window: chrome }
        ConnectionsMenu { window: chrome }
        SystemMenu { window: chrome }
        VolumeMenu { window: chrome }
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

            // The desktop's switches. Screens kept awake show here, since that
            // one is easy to forget.
            StatusPill {
                id: modes

                menu: "modes"
                onHoverChanged: hovered => bar.pillHover(menu, hovered)
                onActivated: bar.pillActivated(menu)

                glyph: String.fromCodePoint(0xf062e)  // md-tune

                Icon {
                    visible: AlwaysOn.active
                    text: String.fromCodePoint(0xf0208)  // md-eye
                    color: modes.lit ? modes.tone : Theme.primary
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

            // Wi-Fi and Bluetooth: the network and the device that are connected.
            StatusPill {
                id: connections

                menu: "connections"
                onHoverChanged: hovered => bar.pillHover(menu, hovered)
                onActivated: bar.pillActivated(menu)

                readonly property var network: Status.wifiNetwork
                readonly property var device: Status.btConnected

                glyph: {
                    if (!Status.wifiLive) return Status.md(0xf05aa);  // md-wifi-off
                    if (!network) return Status.md(0xf092b);          // md-wifi-strength-alert-outline
                    return Status.wifiGlyph(Status.strength(network));
                }

                label: network
                    ? network.name + " " + Math.round(Status.strength(network) * 100) + "%"
                    : "offline"

                Icon {
                    text: {
                        if (!Status.btLive) return Status.md(0xf00b2);       // md-bluetooth-off
                        if (connections.device) return Status.md(0xf00b1);   // md-bluetooth-connect
                        return Status.md(0xf00af);                           // md-bluetooth
                    }
                    color: connections.tone
                }
                Label {
                    visible: text !== ""
                    text: {
                        const device = connections.device;
                        if (!device) return "";
                        const name = Status.deviceName(device);
                        return device.batteryAvailable
                            ? name + " " + Math.round(device.battery * 100) + "%"
                            : name;
                    }
                    color: connections.tone
                }
            }

            StatusPill {
                menu: "volume"
                onHoverChanged: hovered => bar.pillHover(menu, hovered)
                onActivated: bar.pillActivated(menu)

                glyph: Status.volumeGlyph(Status.audio)
                label: Status.volumeText(Status.audio)
                alert: Status.audio !== null && Status.audio.muted
                tint: Theme.hot
            }

            // Free space on the root disk; the menu has the rest of the machine.
            StatusPill {
                menu: "system"
                onHoverChanged: hovered => bar.pillHover(menu, hovered)
                onActivated: bar.pillActivated(menu)

                glyph: String.fromCodePoint(0xf02ca)  // md-harddisk
                label: bar.diskFree
            }

            StatusPill {
                readonly property var battery: UPower.displayDevice
                readonly property bool charging:
                    battery && battery.state === UPowerDeviceState.Charging
                readonly property real level: battery ? battery.percentage : 0

                visible: battery !== null && battery.isPresent

                glyph: {
                    if (!battery) return String.fromCodePoint(0xf0091);  // md-battery-unknown
                    if (level >= 0.995)
                        return String.fromCodePoint(charging ? 0xf0085 : 0xf0079);
                    if (level < 0.10 && !charging)
                        return String.fromCodePoint(0xf0083);            // md-battery-alert

                    const tenth = Math.max(1, Math.floor(level * 10));
                    const charged = [0, 0xf089c, 0xf0086, 0xf0087, 0xf0088, 0xf089d,
                                     0xf0089, 0xf089e, 0xf008a, 0xf008b];
                    return String.fromCodePoint(
                        charging ? charged[tenth] : 0xf0079 + tenth);
                }

                label: {
                    if (!battery) return "";
                    const percent = Math.round(level * 100) + "%";

                    const seconds = charging ? battery.timeToFull : battery.timeToEmpty;
                    if (!seconds) return percent;

                    const hours = Math.floor(seconds / 3600);
                    const minutes = Math.floor((seconds % 3600) / 60);
                    return percent + " (" + hours + ":"
                        + String(minutes).padStart(2, "0") + ")";
                }

                alert: level < 0.25 && !charging
                tint: Theme.hot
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
