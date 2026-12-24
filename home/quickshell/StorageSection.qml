// What fills the disk: a ring with a slice per folder and the same folders as
// a list. A click on a slice or a line picks it: the slice is lit and what is
// inside it shows as an outer ring and under its line. Nothing is deleted
// from here; a folder can be opened in a terminal or in ncdu, read-only.

import Quickshell
import Quickshell.I3
import QtQuick
import QtQuick.Shapes

Item {
    id: section

    // Free space as of now, which the scan's own number lags behind.
    property real free: Disk.free
    property bool tight: false
    property bool running: true

    property string picked: ""
    function toggle(name) {
        picked = picked === name ? "" : name;
    }

    readonly property var entries: Disk.entries
    readonly property var pickedEntry: entries.find(e => e.name === picked) ?? null
    readonly property real whole: entries.reduce((sum, e) => sum + e.bytes, 0) + Disk.free
    // Where each folder's slice starts and ends, in turns from the top.
    readonly property var slices: {
        let at = 0;
        return entries.map(e => {
            const from = at;
            at += e.bytes / section.whole;
            return { name: e.name, from: from, to: at };
        });
    }
    readonly property real biggest: entries.length > 0 ? entries[0].bytes : 1

    readonly property string home: Quickshell.env("HOME")
    function isFolder(entry) {
        return !!entry.path && entry.path.startsWith(home + "/");
    }

    readonly property int ringSize: 164
    readonly property int rowHeight: 22
    readonly property int childHeight: 20
    readonly property int actionsHeight: 30
    function insideHeight(entry) {
        return entry.children.length * childHeight + (isFolder(entry) ? actionsHeight : 0);
    }
    readonly property int contentHeight: !Disk.known ? Tokens.size.row
        : ringSize + 8 + entries.length * rowHeight + (pickedEntry ? insideHeight(pickedEntry) : 0)

    function gigabytes(bytes) {
        const gib = bytes / 1073741824;
        return gib < 10 ? gib.toFixed(1) : String(Math.round(gib));
    }

    // How long ago the scan ran, as of when the section was last shown.
    property real now: Date.now()
    onRunningChanged: if (running) now = Date.now()
    readonly property string measured: {
        const minutes = Math.max(0, Math.floor((now - Disk.scanned.getTime()) / 60000));
        if (minutes < 1) return "just now";
        if (minutes < 60) return minutes + " min ago";
        if (minutes < 48 * 60) return Math.floor(minutes / 60) + " h ago";
        return Math.floor(minutes / (24 * 60)) + " days ago";
    }

    // Through Sway, like the launcher: a child of the bar would die with it.
    function launch(command) {
        I3.dispatch("exec \"" + command.replace(/\\/g, "\\\\").replace(/"/g, "\\\"") + "\"");
    }
    function quoted(path) {
        return "'" + path.replace(/'/g, "'\\''") + "'";
    }

    // One slow wave runs round the slices.
    property real phase: 0
    NumberAnimation on phase {
        from: 0
        to: 1
        duration: 3400
        loops: Animation.Infinite
        running: section.running && section.visible
    }

    Label {
        visible: !Disk.known
        height: Tokens.size.row
        verticalAlignment: Text.AlignVCenter
        leftPadding: Tokens.spacing.small
        color: Ink.dim
        text: "not measured yet"
    }

    Item {
        id: ring

        readonly property real center: section.ringSize / 2
        readonly property real inner: 38
        readonly property real outer: 62
        property string hovered: ""

        visible: Disk.known
        width: section.ringSize
        height: section.ringSize

        function sliceAt(x, y) {
            const dx = x - center, dy = y - center, r = Math.hypot(dx, dy);
            if (r < inner || r > outer + 6) return "";
            let turn = Math.atan2(dx, -dy) / (2 * Math.PI);
            if (turn < 0) turn += 1;
            const slice = section.slices.find(s => turn >= s.from && turn < s.to);
            return slice ? slice.name : "";
        }

        // What is free.
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: Qt.alpha(Theme.background, 0.45)
                strokeWidth: ring.outer - ring.inner
                capStyle: ShapePath.FlatCap
                PathAngleArc {
                    centerX: ring.center; centerY: ring.center
                    radiusX: (ring.inner + ring.outer) / 2; radiusY: radiusX
                    startAngle: -90; sweepAngle: 360
                }
            }
        }

        Repeater {
            model: section.slices

            Shape {
                id: slice

                required property var modelData
                required property int index
                readonly property bool lit: section.picked === modelData.name
                // The lit slice stands out of the ring.
                property real lift: lit ? 4 : 0
                Behavior on lift { Anim { motion: Motion.fastSpatial } }
                readonly property real rest: Math.max(0.3, 0.95 - index * 0.09)
                readonly property real sweep: Math.max(0.6, (modelData.to - modelData.from) * 360 - 2.4)

                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                opacity: lit || ring.hovered === modelData.name ? 1
                    : rest * (0.82 + 0.18 * Math.sin((section.phase - index * 0.11) * 2 * Math.PI))

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: slice.lit ? Ink.mark : Ink.text
                    strokeWidth: ring.outer - ring.inner + slice.lift
                    capStyle: ShapePath.FlatCap
                    PathAngleArc {
                        centerX: ring.center; centerY: ring.center
                        radiusX: (ring.inner + ring.outer + slice.lift) / 2; radiusY: radiusX
                        startAngle: -90 + slice.modelData.from * 360 + 1.2
                        sweepAngle: slice.sweep
                    }
                }
            }
        }

        // What is inside the picked folder, as a ring outside its slice.
        Repeater {
            model: {
                const entry = section.pickedEntry;
                if (!entry || entry.children.length === 0) return [];
                const slice = section.slices.find(s => s.name === entry.name);
                let at = slice.from;
                return entry.children.map(child => {
                    const from = at;
                    at += (slice.to - slice.from) * child.bytes / entry.bytes;
                    return { from: from, to: at };
                });
            }

            Shape {
                id: part

                required property var modelData
                required property int index

                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                opacity: Math.max(0.35, 1 - index * 0.13)
                    * (0.75 + 0.25 * Math.sin((section.phase * 2 - index * 0.2) * 2 * Math.PI))

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: Ink.text
                    strokeWidth: 7
                    capStyle: ShapePath.FlatCap
                    PathAngleArc {
                        centerX: ring.center; centerY: ring.center
                        radiusX: ring.outer + 12; radiusY: radiusX
                        startAngle: -90 + part.modelData.from * 360 + 1.2
                        sweepAngle: Math.max(0.6, (part.modelData.to - part.modelData.from) * 360 - 2.4)
                    }
                }
            }
        }

        // It is a disk: a track turns inside the ring.
        Item {
            anchors.fill: parent
            rotation: section.phase * 36

            Repeater {
                model: 10

                Shape {
                    required property int index
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: Qt.alpha(Theme.textBright, 0.55)
                        strokeWidth: 1.4
                        PathAngleArc {
                            centerX: ring.center; centerY: ring.center
                            radiusX: ring.inner - 6; radiusY: radiusX
                            startAngle: index * 36; sweepAngle: 24
                        }
                    }
                }
            }
        }

        Text {
            id: freeText
            anchors.horizontalCenter: parent.horizontalCenter
            y: ring.center - 17
            text: section.gigabytes(section.free)
            color: section.tight ? Theme.hot : Theme.textBright
            font.family: Theme.fontFamily
            font.pixelSize: 22
            font.bold: true
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: freeText.bottom
            anchors.topMargin: -2
            text: "G FREE"
            color: section.tight ? Theme.hot : Ink.text
            font.family: Theme.fontFamily
            font.pixelSize: 9
            font.letterSpacing: 1
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: ring.hovered !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPositionChanged: event => ring.hovered = ring.sliceAt(event.x, event.y)
            onExited: ring.hovered = ""
            onClicked: event => {
                const name = ring.sliceAt(event.x, event.y);
                if (name !== "") section.toggle(name);
            }
        }
    }

    // Beside the ring: the picked folder, or the whole disk.
    Column {
        visible: Disk.known
        anchors.left: ring.right
        anchors.leftMargin: Tokens.spacing.large
        anchors.right: parent.right
        y: 30
        spacing: 10

        Row {
            spacing: Tokens.spacing.large

            Readout {
                value: section.gigabytes(section.pickedEntry ? section.pickedEntry.bytes : Disk.used)
                unit: "G"
                caption: section.pickedEntry ? section.pickedEntry.name : "used"
                size: 26
                tint: section.pickedEntry ? Ink.mark : Theme.textBright
            }
            Readout {
                value: String(Math.round(100 * (section.pickedEntry ? section.pickedEntry.bytes : Disk.used)
                                         / Math.max(1, Disk.total)))
                unit: "%"
                caption: "of disk"
                size: 26
            }
        }
        Column {
            spacing: 3

            Label {
                text: "OF " + section.gigabytes(Disk.total) + " G"
                font.pixelSize: 9
                font.letterSpacing: 1
                color: Ink.dim
            }
            Label {
                text: "MEASURED " + section.measured.toUpperCase()
                font.pixelSize: 9
                font.letterSpacing: 1
                color: Ink.faint
            }
        }
    }

    // A line of the list: a name, its size as a tube and as a number.
    component Line: Item {
        id: line

        property string name
        property real bytes: 0
        property bool lit: false
        property int indent: 0
        property real dim: 1
        readonly property color ink: lit ? Ink.marked : Ink.text

        Label {
            x: 8 + line.indent
            width: 116 - line.indent
            anchors.verticalCenter: parent.verticalCenter
            text: line.name
            font.bold: line.lit
            elide: Text.ElideRight
            color: Qt.alpha(line.ink, line.dim)
        }
        Liquid {
            x: 132
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(8, (line.width - 132 - 62) * line.bytes / section.biggest)
            height: 8
            level: 1
            tint: line.ink
            running: section.running
        }
        Text {
            anchors.right: unit.left
            anchors.rightMargin: 3
            anchors.baseline: unit.baseline
            text: section.gigabytes(line.bytes)
            color: Qt.alpha(line.lit ? Ink.marked : Theme.textBright, line.dim)
            font.family: Theme.fontFamily
            font.pixelSize: Tokens.fontSize.smaller
            font.bold: true
        }
        Label {
            id: unit
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: "G"
            font.pixelSize: 10
            color: Qt.alpha(line.ink, 0.8)
        }
    }

    Column {
        visible: Disk.known
        y: section.ringSize + 8
        width: parent.width

        Repeater {
            model: section.entries

            Column {
                id: entry

                required property var modelData
                readonly property bool lit: section.picked === modelData.name

                width: parent.width

                Item {
                    width: parent.width
                    height: section.rowHeight

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: Qt.alpha(Theme.background, entry.lit ? 0.35 : hover.hovered ? 0.3 : 0)
                        Behavior on color { CAnim { motion: Motion.fastEffect } }
                    }
                    Cut {
                        anchors.fill: parent
                        radius: 6
                        corner: 11
                        shown: entry.lit
                        running: section.running
                    }
                    Line {
                        anchors.fill: parent
                        name: entry.modelData.name
                        bytes: entry.modelData.bytes
                        lit: entry.lit
                    }
                    HoverHandler {
                        id: hover
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler { onTapped: section.toggle(entry.modelData.name) }
                }

                // What is inside it, opened in place.
                Item {
                    id: inside

                    property real shown: entry.lit ? section.insideHeight(entry.modelData) : 0
                    Behavior on shown {
                        id: opening
                        Anim { motion: opening.targetValue > inside.shown ? Motion.fastSpatial : Motion.standard }
                    }

                    width: parent.width
                    height: Math.max(0, shown)
                    visible: height > 0
                    clip: true

                    Column {
                        width: parent.width

                        Repeater {
                            model: entry.modelData.children

                            Line {
                                required property var modelData
                                width: parent.width
                                height: section.childHeight
                                name: modelData.name
                                bytes: modelData.bytes
                                indent: 14
                                dim: 0.85
                            }
                        }

                        Item {
                            visible: section.isFolder(entry.modelData)
                            width: parent.width
                            height: section.actionsHeight

                            Row {
                                x: 22
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Tokens.spacing.small

                                HudButton {
                                    text: "open folder"
                                    running: section.running
                                    onClicked: section.launch(
                                        "ghostty --working-directory=" + section.quoted(entry.modelData.path))
                                }
                                HudButton {
                                    text: "biggest files"
                                    running: section.running
                                    onClicked: section.launch(
                                        "ghostty -e " + Paths.ncdu + " -r " + section.quoted(entry.modelData.path))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
