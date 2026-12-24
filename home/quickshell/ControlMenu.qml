// The control panel: a tile per switch, the levels as liquids, and the
// machine's readings. Nothing swaps views: the Wi-Fi and the Bluetooth tile
// open their list under the first row of tiles, the volume's reading opens
// the outputs under the levels, and the disk's reading and the machine's open
// what fills the disk and the rest of the readings at the bottom;
// the panel grows, and the same click closes it again.

import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts

MenuPage {
    id: menu

    name: "control"

    // What is opened in place: "wifi", "bluetooth", "sound", "system", "storage" or "".
    property string opened: ""
    function toggle(section) {
        opened = opened === section ? "" : section;
    }
    onActiveChanged: if (!active) opened = ""
    onOpenedChanged: if (opened !== "storage") storage.picked = ""

    typing: opened === "wifi" && wifi.typing

    readonly property int gap: Tokens.spacing.small
    readonly property int tileHeight: 44
    readonly property int meterHeight: 26
    readonly property int readoutHeight: 52
    readonly property int systemHeight: 204

    readonly property int meters: brightness >= 0 ? 3 : 2
    readonly property int listHeight: opened === "wifi" ? wifi.contentHeight + gap
        : opened === "bluetooth" ? bluetooth.contentHeight + gap : 0

    contentWidth: 348
    contentHeight: 2 * tileHeight + gap + listHeight + 14 + meters * meterHeight + soundHeight + 12
        + readoutHeight + (opened === "system" ? systemHeight : 0) + storageHeight

    // The lists grow and shrink as the panel around them does.
    property real listShown: listHeight
    Behavior on listShown {
        id: listing
        Anim { motion: listing.targetValue > menu.listShown ? Motion.fastSpatial : Motion.standard }
    }
    property real soundShown: soundHeight
    Behavior on soundShown {
        id: sounding
        Anim { motion: sounding.targetValue > menu.soundShown ? Motion.fastSpatial : Motion.standard }
    }
    readonly property int storageHeight: opened === "storage" ? storage.contentHeight + Tokens.spacing.medium : 0
    property real storageShown: storageHeight
    Behavior on storageShown {
        id: storing
        Anim { motion: storing.targetValue > menu.storageShown ? Motion.fastSpatial : Motion.standard }
    }
    property real systemShown: opened === "system" ? systemHeight : 0
    Behavior on systemShown {
        id: reading
        Anim { motion: reading.targetValue > menu.systemShown ? Motion.fastSpatial : Motion.standard }
    }

    // The machine's readings, taken only while the panel is open (home/stats.py).
    property var stats: null
    Process {
        command: [Paths.stats]
        running: menu.active
        stdout: SplitParser {
            onRead: line => menu.stats = JSON.parse(line)
        }
    }

    function gigabytes(bytes) {
        const gib = bytes / 1073741824;
        return gib < 10 ? gib.toFixed(1) : String(Math.round(gib));
    }

    readonly property real diskUsed: stats ? stats.diskUsed / stats.diskTotal : 0
    readonly property bool diskTight: diskUsed > 0.9
    // The CPU's threads in three groups, for the small equaliser.
    readonly property var thirds: {
        if (!stats) return [0, 0, 0];
        const cores = stats.cores, n = Math.ceil(cores.length / 3);
        return [0, 1, 2].map(i => Math.max(0, ...cores.slice(i * n, (i + 1) * n)));
    }

    // The backlight, where there is one. While it is dragged the reading
    // lags behind, so the level shown is the one that was set.
    property real brightnessSet: -1
    readonly property real brightness: brightnessSet >= 0 ? brightnessSet : stats ? stats.brightness : -1
    function dim(fraction) {
        brightnessSet = Math.max(0.01, fraction);
        if (!setter.running) setter.start();
        forget.restart();
    }
    Timer {
        id: setter
        interval: 40
        onTriggered: Quickshell.execDetached(
            [Paths.brightness, "set", Math.round(menu.brightnessSet * 100) + "%"])
    }
    Timer {
        id: forget
        interval: 2500
        onTriggered: menu.brightnessSet = -1
    }

    // Sound: the output's volume, and the microphone behind the noise filter
    // of machines/nixos. Behind the filter the gain and the mute are the
    // hardware's, which the mute key and its light go by.
    readonly property PwNodeAudio audio: Status.audio
    readonly property bool muted: audio !== null && audio.muted

    // Where the sound can go; worth a list only when there is a choice.
    readonly property var outputs: Pipewire.nodes.values
        .filter(n => n.isSink && !n.isStream && n.audio)
        .sort((a, b) => ((b === Status.sink) - (a === Status.sink)) || nick(a).localeCompare(nick(b)))
        .slice(0, 4)
    readonly property int soundHeight:
        opened === "sound" ? outputs.length * (Tokens.size.row + Tokens.spacing.extraSmall) : 0
    PwObjectTracker { objects: menu.outputs }

    function nick(node) {
        return node.nickname || node.description || node.name;
    }
    // Outputs of one card share a nickname (UMC204HD Line A and B); spell
    // those out by their description.
    function outputName(node) {
        const name = nick(node);
        return outputs.some(o => o !== node && nick(o) === name) ? node.description || name : name;
    }
    function outputGlyph(node) {
        const name = (node.name || "").toLowerCase();
        if (name.startsWith("bluez")) return String.fromCodePoint(0xf02cb);  // md-headphones
        if (name.includes("hdmi") || name.includes("displayport"))
            return String.fromCodePoint(0xf0379);                            // md-monitor
        return String.fromCodePoint(0xf04c3);                                // md-speaker
    }

    readonly property PwNode mic: Pipewire.defaultAudioSource
    readonly property var inputs: Pipewire.nodes.values.filter(n => !n.isSink && !n.isStream && n.audio)
    readonly property PwNode filter: inputs.find(n => n.name === "rnnoise_source") ?? null
    readonly property PwNode rawMic: inputs.find(n => n.name.startsWith("alsa_input")) ?? null
    readonly property bool filtered: mic !== null && mic === filter
    readonly property PwNodeAudio gain: filtered && rawMic ? rawMic.audio : mic ? mic.audio : null
    readonly property bool micMuted: gain !== null && gain.muted

    PwObjectTracker { objects: [menu.mic, menu.filter, menu.rawMic].filter(n => n !== null) }

    // What the microphone hears while the panel is open; before the filter,
    // as that is what the gain acts on.
    PwNodePeakMonitor {
        id: heard
        node: menu.filtered && menu.rawMic ? menu.rawMic : menu.mic
        enabled: menu.active && node !== null
    }
    readonly property real micLevel: Math.pow(Math.max(0, ...heard.peaks), 3)

    // A level as a liquid in a tube, with its icon and its reading. Unless
    // `fixed`, pressing or dragging the tube sets it.
    component Meter: Item {
        id: meter

        property string icon
        property real iconValue: 1
        property bool iconLive: true
        property real level: 0
        property string value
        property bool quiet: false
        property bool alarm: false
        property bool fixed: false
        property int valueWidth: 28
        // The reading is a button that opens something, and whether that is open.
        property bool expandable: false
        property bool expanded: false

        signal moved(real fraction)
        signal iconClicked()
        signal valueClicked()

        Layout.fillWidth: true
        Layout.preferredHeight: menu.meterHeight

        HudIcon {
            anchors.verticalCenter: parent.verticalCenter
            kind: meter.icon
            value: meter.iconValue
            live: meter.iconLive
            tint: meter.quiet ? Ink.faint : meter.alarm ? Theme.hot : Ink.text
            running: menu.active

            HoverHandler { cursorShape: meter.fixed ? Qt.ArrowCursor : Qt.PointingHandCursor }
            TapHandler { onTapped: meter.iconClicked() }
        }

        Liquid {
            id: tube
            anchors.verticalCenter: parent.verticalCenter
            x: 32
            width: parent.width - x - reading.width - Tokens.spacing.small
            height: 12
            level: meter.level
            held: grab.pressed
            tint: meter.quiet ? Ink.faint : meter.alarm ? Theme.hot : Ink.text
            running: menu.active
        }

        MouseArea {
            id: grab
            anchors.fill: tube
            anchors.topMargin: -6
            anchors.bottomMargin: -6
            enabled: !meter.fixed
            cursorShape: meter.fixed ? Qt.ArrowCursor : Qt.SizeHorCursor

            function at(x) { return Math.max(0, Math.min(1, x / Math.max(1, width))); }
            onPressed: event => meter.moved(at(event.x))
            onPositionChanged: event => { if (pressed) meter.moved(at(event.x)); }
        }

        Item {
            id: reading
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(meter.valueWidth, number.implicitWidth) + (meter.expandable ? 12 : 0)
            height: 20

            Rectangle {
                anchors.fill: parent
                visible: meter.expandable
                radius: 6
                color: Qt.alpha(Theme.background, readingHover.hovered ? 0.55 : 0.35)
            }
            Cut {
                anchors.fill: parent
                radius: 6
                corner: 10
                shown: meter.expanded
                running: menu.active
            }
            Text {
                id: number
                anchors.right: parent.right
                anchors.rightMargin: meter.expandable ? 6 : 0
                anchors.verticalCenter: parent.verticalCenter
                text: meter.value
                color: meter.expanded ? Ink.marked
                    : meter.alarm ? Theme.hot : meter.quiet ? Ink.dim : Theme.textBright
                font.family: Theme.fontFamily
                font.pixelSize: Tokens.fontSize.smaller
                font.bold: true
            }
            HoverHandler {
                id: readingHover
                enabled: meter.expandable
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                enabled: meter.expandable
                onTapped: meter.valueClicked()
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: menu.tileHeight
            spacing: menu.gap

            Tile {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                title: "Wi-Fi"
                sub: !Status.wifiLive ? "off" : Status.wifiNetwork ? Status.wifiNetwork.name : "not connected"
                icon: "signal"
                iconValue: Status.wifiNetwork ? Status.strength(Status.wifiNetwork) : 1
                on: Status.wifiLive
                opened: menu.opened === "wifi"
                onClicked: menu.toggle("wifi")
            }
            Tile {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                title: "Bluetooth"
                sub: !Status.btLive ? "off" : Status.btConnected ? Status.deviceName(Status.btConnected) : "no device"
                icon: "bluetooth"
                on: Status.btLive
                opened: menu.opened === "bluetooth"
                available: Status.btAdapter !== null
                onClicked: menu.toggle("bluetooth")
            }
            Tile {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                title: "Always on"
                sub: AlwaysOn.active ? "screens stay on" : "screens may sleep"
                icon: "eye"
                on: AlwaysOn.active
                onClicked: AlwaysOn.toggle()
            }
        }

        // Wi-Fi's or Bluetooth's list, opened in place.
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(0, menu.listShown)
            clip: true

            WifiSection {
                id: wifi
                page: menu
                y: menu.gap
                width: parent.width
                height: contentHeight
                opacity: menu.opened === "wifi" ? 1 : 0
                visible: opacity > 0
                enabled: menu.opened === "wifi"
                Behavior on opacity { Anim { motion: Motion.fastEffect } }
            }
            BluetoothSection {
                id: bluetooth
                page: menu
                y: menu.gap
                width: parent.width
                height: contentHeight
                opacity: menu.opened === "bluetooth" ? 1 : 0
                visible: opacity > 0
                enabled: menu.opened === "bluetooth"
                Behavior on opacity { Anim { motion: Motion.fastEffect } }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: menu.gap
            Layout.preferredHeight: menu.tileHeight
            spacing: menu.gap

            Tile {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                title: "Zoomed out"
                sub: Mode.zoomedOut ? "frame and gaps" : "whole screen"
                icon: "zoom"
                on: Mode.zoomedOut
                onClicked: Mode.toggle()
            }
            Tile {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                title: "Glass"
                sub: Glass.on ? "translucent" : "opaque"
                icon: "drop"
                on: Glass.on
                onClicked: Glass.toggle()
            }
            Tile {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                title: "Mic filter"
                sub: menu.filtered ? "noise removal" : "raw microphone"
                icon: "wave"
                on: menu.filtered
                available: menu.filter !== null && menu.rawMic !== null
                onClicked: Pipewire.preferredDefaultAudioSource = menu.filtered ? menu.rawMic : menu.filter
            }
        }

        Item { Layout.preferredHeight: 14 }

        Meter {
            visible: menu.brightness >= 0
            icon: "sun"
            level: Math.max(0, menu.brightness)
            value: String(Math.round(Math.max(0, menu.brightness) * 100))
            onMoved: fraction => menu.dim(fraction)
        }
        // A click on the icon mutes; the reading opens the outputs.
        Meter {
            expandable: menu.outputs.length > 1
            expanded: menu.opened === "sound"
            onValueClicked: menu.toggle("sound")
            icon: "speaker"
            iconValue: menu.muted || !menu.audio ? 0 : 1
            level: menu.audio ? Math.min(1, menu.audio.volume) : 0
            value: menu.audio ? String(Math.round(menu.audio.volume * 100)) : "--"
            quiet: menu.muted
            onMoved: fraction => { if (menu.audio) menu.audio.volume = fraction; }
            onIconClicked: if (menu.audio) menu.audio.muted = !menu.audio.muted
        }
        Meter {
            icon: "mic"
            iconValue: menu.micMuted ? 0 : Math.min(1, menu.micLevel * 4)
            level: menu.gain ? Math.min(1, menu.gain.volume) : 0
            value: menu.gain ? String(Math.round(menu.gain.volume * 100)) : "--"
            quiet: menu.micMuted
            onMoved: fraction => { if (menu.gain) menu.gain.volume = fraction; }
            onIconClicked: if (menu.gain) menu.gain.muted = !menu.gain.muted
        }

        // The outputs, opened in place.
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(0, menu.soundShown)
            clip: true

            ColumnLayout {
                width: parent.width
                spacing: Tokens.spacing.extraSmall
                opacity: menu.opened === "sound" ? 1 : 0
                Behavior on opacity { Anim { motion: Motion.fastEffect } }

                Repeater {
                    model: menu.outputs

                    MenuRow {
                        id: output

                        required property var modelData
                        required property int index

                        page: menu
                        entryIndex: index
                        current: modelData === Status.sink
                        clickable: !current
                        // Persist the preferred sink across device reconnections.
                        onClicked: Pipewire.preferredDefaultAudioSink = output.modelData

                        Icon {
                            text: menu.outputGlyph(output.modelData)
                            color: output.current ? Ink.mark : Qt.alpha(output.tone, 0.75)
                        }
                        Label {
                            Layout.fillWidth: true
                            text: menu.outputName(output.modelData)
                            font.bold: output.current
                            elide: Text.ElideMiddle
                            color: output.current ? Ink.mark : output.tone
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: 5
            Layout.bottomMargin: 6
            Layout.preferredHeight: 1
            color: Qt.alpha(Ink.text, 0.25)
        }

        // The battery, and the machine's readings as two buttons that open more.
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: menu.readoutHeight
            spacing: Tokens.spacing.small

            RowLayout {
                visible: Status.hasBattery
                spacing: Tokens.spacing.small

                Item {
                    implicitWidth: 18
                    implicitHeight: 36

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 7
                        height: 3
                        color: Qt.alpha(Theme.textBright, 0.5)
                    }
                    Liquid {
                        y: 3
                        width: parent.width
                        height: parent.height - 3
                        radius: 3
                        upright: true
                        level: Status.batteryLevel
                        // It bubbles harder while it fills.
                        stir: Status.charging ? 0.6 : 0
                        tint: Status.batteryLevel < 0.2 && !Status.charging ? Theme.hot : Ink.text
                        running: menu.active
                    }
                }
                Readout {
                    value: String(Math.round(Status.batteryLevel * 100))
                    unit: "%"
                    caption: Status.charging ? "charging " + Status.batteryTime : Status.batteryTime || "full"
                }
            }

            // The disk opens what fills it.
            Item {
                id: disk

                readonly property bool lit: menu.opened === "storage"
                readonly property color ink: lit ? Ink.marked : menu.diskTight ? Theme.hot : Ink.text

                Layout.preferredWidth: 98
                Layout.fillHeight: true

                Rectangle {
                    anchors.fill: parent
                    radius: Tokens.rounding.small
                    color: Qt.alpha(Theme.background, diskHover.hovered ? 0.55 : 0.35)
                    Behavior on color { CAnim { motion: Motion.fastEffect } }
                }
                Cut {
                    anchors.fill: parent
                    shown: disk.lit
                    running: menu.active
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 6

                    HudIcon {
                        kind: "disk"
                        value: menu.diskUsed
                        tint: disk.ink
                        running: menu.active
                    }
                    Readout {
                        value: menu.stats ? menu.gigabytes(menu.stats.diskFree) : "--"
                        unit: "G"
                        caption: "free"
                        size: 17
                        tint: disk.lit ? Ink.marked : menu.diskTight ? Theme.hot : Theme.textBright
                        ink: disk.ink
                    }
                    Item { Layout.fillWidth: true }
                }

                HoverHandler {
                    id: diskHover
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler { onTapped: menu.toggle("storage") }
            }

            // The processor and its heat open the rest of the readings.
            Item {
                id: machine

                readonly property bool lit: menu.opened === "system"
                readonly property color ink: lit ? Ink.marked : Ink.text

                Layout.fillWidth: true
                Layout.fillHeight: true

                Rectangle {
                    anchors.fill: parent
                    radius: Tokens.rounding.small
                    color: Qt.alpha(Theme.background, machineHover.hovered ? 0.55 : 0.35)
                    Behavior on color { CAnim { motion: Motion.fastEffect } }
                }
                Cut {
                    anchors.fill: parent
                    shown: machine.lit
                    running: menu.active
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 6

                    Equaliser {
                        Layout.alignment: Qt.AlignVCenter
                        levels: menu.thirds
                        cells: 5
                        cellWidth: 3
                        cellHeight: 3
                        tint: machine.lit ? Ink.marked : "transparent"
                    }
                    Readout {
                        value: menu.stats ? String(menu.stats.cpu).padStart(2, "0") : "--"
                        unit: "%"
                        caption: "cpu"
                        size: 17
                        tint: machine.lit ? Ink.marked : Theme.textBright
                        ink: machine.ink
                    }
                    Item { Layout.fillWidth: true }
                    Liquid {
                        implicitWidth: 8
                        implicitHeight: 28
                        upright: true
                        level: menu.stats ? menu.stats.temp / 100 : 0
                        tint: machine.lit ? Ink.marked : menu.stats && menu.stats.temp >= 85 ? Theme.hot : Ink.text
                        running: menu.active
                    }
                    Readout {
                        value: menu.stats && menu.stats.temp >= 0 ? String(menu.stats.temp) : "--"
                        unit: "°"
                        caption: "temp"
                        size: 17
                        tint: machine.lit ? Ink.marked : Theme.textBright
                        ink: machine.ink
                    }
                }

                HoverHandler {
                    id: machineHover
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler { onTapped: menu.toggle("system") }
            }
        }

        // What fills the disk, opened in place.
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(0, menu.storageShown)
            clip: true

            StorageSection {
                id: storage
                y: Tokens.spacing.medium
                width: parent.width
                height: contentHeight
                free: menu.stats ? menu.stats.diskFree : Disk.free
                tight: menu.diskTight
                running: menu.active && menu.opened === "storage"
                opacity: menu.opened === "storage" ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { Anim { motion: Motion.fastEffect } }
            }
        }

        // The readings, opened in place.
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(0, menu.systemShown)
            clip: true

            ColumnLayout {
                y: Tokens.spacing.medium
                width: parent.width
                height: menu.systemHeight - y
                spacing: 0
                opacity: menu.opened === "system" ? 1 : 0
                Behavior on opacity { Anim { motion: Motion.fastEffect } }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    spacing: Tokens.spacing.medium

                    Equaliser {
                        Layout.alignment: Qt.AlignVCenter
                        levels: menu.stats ? menu.stats.cores : []
                        cellWidth: Math.max(4, Math.min(10, Math.floor(200 / Math.max(1, levels.length)) - 5))
                    }
                    Item { Layout.fillWidth: true }
                    Readout {
                        value: menu.stats ? menu.stats.load.toFixed(1) : "--"
                        caption: (menu.stats ? menu.stats.cores.length : 0) + " threads · load"
                        size: 17
                    }
                }

                Meter {
                    fixed: true
                    valueWidth: 56
                    icon: "memory"
                    level: menu.stats ? menu.stats.memUsed / menu.stats.memTotal : 0
                    value: menu.stats
                        ? menu.gigabytes(menu.stats.memUsed) + "/" + menu.gigabytes(menu.stats.memTotal) : "--"
                }
                Meter {
                    fixed: true
                    valueWidth: 56
                    icon: "disk"
                    iconValue: menu.diskUsed
                    level: menu.diskUsed
                    alarm: menu.diskTight
                    value: menu.stats
                        ? menu.gigabytes(menu.stats.diskUsed) + "/" + menu.gigabytes(menu.stats.diskTotal) : "--"
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.spacing.small
                    spacing: Tokens.spacing.medium

                    Dial {
                        level: menu.stats ? menu.stats.temp / 100 : 0
                        running: menu.active && menu.opened === "system"
                    }
                    Readout {
                        value: menu.stats && menu.stats.temp >= 0 ? String(menu.stats.temp) : "--"
                        unit: "°C"
                        caption: "cpu"
                        size: 28
                    }
                    Item { Layout.fillWidth: true }
                    ColumnLayout {
                        spacing: 2

                        RowLayout {
                            visible: menu.stats !== null && menu.stats.fan >= 0
                            Layout.alignment: Qt.AlignRight
                            spacing: 4

                            HudIcon {
                                kind: "fan"
                                size: 16
                                live: menu.stats !== null && menu.stats.fan > 0
                                tint: live ? Ink.mark : Ink.dim
                                running: menu.active
                            }
                            Label {
                                text: menu.stats ? menu.stats.fan + " rpm" : ""
                                color: Theme.textBright
                            }
                        }
                        Label {
                            visible: menu.stats !== null && menu.stats.watts > 0
                            Layout.alignment: Qt.AlignRight
                            text: menu.stats ? menu.stats.watts.toFixed(1) + " W" : ""
                            color: Theme.textBright
                        }
                    }
                }

                Item { Layout.fillHeight: true }
            }
        }

        Item { Layout.fillHeight: true }
    }
}
