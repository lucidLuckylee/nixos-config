// The control panel's icons, drawn so that they can move: signal arcs that
// ripple, an eye that blinks, a drop that sloshes. `live` is whether what the
// icon stands for is on, `value` its reading where it has one (signal
// strength, a microphone's level, a disk's used share). They only move while
// `running`.

import QtQuick
import QtQuick.Shapes

Item {
    id: icon

    property string kind
    property color tint: Ink.text
    property bool running: true
    property bool live: true
    property real value: 1
    property int size: 20

    implicitWidth: size
    implicitHeight: size

    // One turn every 2.4 s. What is drawn from it uses whole multiples of a
    // turn, so the jump back to 0 does not show.
    property real phase: 0
    NumberAnimation on phase {
        from: 0
        to: 1
        duration: 2400
        loops: Animation.Infinite
        running: icon.running && icon.visible
    }
    readonly property bool moving: running && live

    function swing(offset, speed) {
        return 0.5 + 0.5 * Math.sin((phase * (speed || 1) + offset) * 2 * Math.PI);
    }
    // Waves that run outwards, ring by ring.
    function ripple(ring) {
        return moving ? 0.35 + 0.65 * swing(-ring * 0.18) : 1;
    }

    Loader {
        width: 20
        height: 20
        scale: icon.size / 20
        transformOrigin: Item.TopLeft
        sourceComponent: ({
            "signal": signalArt, "bluetooth": bluetoothArt, "eye": eyeArt, "zoom": zoomArt,
            "drop": dropArt, "wave": waveArt, "sun": sunArt, "speaker": speakerArt,
            "mic": micArt, "disk": diskArt, "fan": fanArt, "memory": memoryArt,
            "spinner": spinnerArt
        })[icon.kind] ?? null
    }

    // Signal strength as arcs over a dot.
    Component {
        id: signalArt
        Shape {
            id: art
            readonly property int bars: Math.ceil(Math.max(0, Math.min(1, icon.value)) * 3)
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: -1
                fillColor: icon.tint
                PathAngleArc { centerX: 10; centerY: 16; radiusX: 1.8; radiusY: 1.8; startAngle: 0; sweepAngle: 360 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeWidth: 2
                capStyle: ShapePath.RoundCap
                strokeColor: Qt.alpha(icon.tint, art.bars >= 1 ? icon.ripple(1) : 0.2)
                PathAngleArc { centerX: 10; centerY: 16; radiusX: 4.5; radiusY: 4.5; startAngle: -135; sweepAngle: 90 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeWidth: 2
                capStyle: ShapePath.RoundCap
                strokeColor: Qt.alpha(icon.tint, art.bars >= 2 ? icon.ripple(2) : 0.2)
                PathAngleArc { centerX: 10; centerY: 16; radiusX: 9; radiusY: 9; startAngle: -135; sweepAngle: 90 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeWidth: 2
                capStyle: ShapePath.RoundCap
                strokeColor: Qt.alpha(icon.tint, art.bars >= 3 ? icon.ripple(3) : 0.2)
                PathAngleArc { centerX: 10; centerY: 16; radiusX: 13.5; radiusY: 13.5; startAngle: -135; sweepAngle: 90 }
            }
        }
    }

    // Bluetooth sends out rings while it is on.
    Component {
        id: bluetoothArt
        Item {
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    readonly property real at: (icon.phase + index * 0.5) % 1
                    visible: icon.moving
                    anchors.centerIn: parent
                    width: 6 + 16 * at
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: 1
                    border.color: Qt.alpha(icon.tint, 0.8 * (1 - at))
                }
            }
            Text {
                anchors.centerIn: parent
                text: String.fromCodePoint(icon.live ? 0xf00af : 0xf00b2)  // md-bluetooth / md-bluetooth-off
                color: icon.tint
                font.family: Theme.iconFont
                font.pixelSize: 14
            }
        }
    }

    // An eye that looks around and blinks; shut while what it watches is off.
    Component {
        id: eyeArt
        Item {
            Shape {
                id: art
                readonly property real lid: !icon.live ? 0.1
                    : icon.phase > 0.92 ? Math.max(0.1, Math.abs(icon.phase - 0.96) / 0.04) : 1
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: icon.tint
                    strokeWidth: 1.6
                    startX: 2
                    startY: 10
                    PathQuad { x: 18; y: 10; controlX: 10; controlY: 10 - 11 * art.lid }
                    PathQuad { x: 2; y: 10; controlX: 10; controlY: 10 + 11 * art.lid }
                }
            }
            Rectangle {
                visible: art.lid > 0.5
                x: 10 - width / 2 + (icon.moving ? 2.5 * Math.sin(icon.phase * 2 * Math.PI) : 0)
                y: 10 - height / 2
                width: 4.4
                height: 4.4
                radius: 2.2
                color: icon.tint
            }
        }
    }

    // Corner marks that close in and open out.
    Component {
        id: zoomArt
        Shape {
            id: art
            readonly property real half: 7.5 * (icon.moving ? 0.72 + 0.28 * icon.swing(0) : 1)
            readonly property real arm: half * 0.55
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                fillColor: "transparent"
                strokeColor: icon.tint
                strokeWidth: 1.8
                startX: 10 - art.half
                startY: 10 - art.half + art.arm
                PathLine { x: 10 - art.half; y: 10 - art.half }
                PathLine { x: 10 - art.half + art.arm; y: 10 - art.half }
                PathMove { x: 10 + art.half - art.arm; y: 10 - art.half }
                PathLine { x: 10 + art.half; y: 10 - art.half }
                PathLine { x: 10 + art.half; y: 10 - art.half + art.arm }
                PathMove { x: 10 + art.half; y: 10 + art.half - art.arm }
                PathLine { x: 10 + art.half; y: 10 + art.half }
                PathLine { x: 10 + art.half - art.arm; y: 10 + art.half }
                PathMove { x: 10 - art.half + art.arm; y: 10 + art.half }
                PathLine { x: 10 - art.half; y: 10 + art.half }
                PathLine { x: 10 - art.half; y: 10 + art.half - art.arm }
            }
        }
    }

    // A drop: half full and sloshing while live, solid otherwise.
    Component {
        id: dropArt
        Shape {
            id: art
            readonly property real roll: icon.running ? 2 * Math.sin(icon.phase * 2 * Math.PI) : 0
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                fillColor: icon.live ? "transparent" : icon.tint
                strokeColor: icon.tint
                strokeWidth: 1.5
                startX: 10
                startY: 2
                PathCubic { x: 10; y: 17; control1X: 17; control1Y: 9; control2X: 16; control2Y: 17 }
                PathCubic { x: 10; y: 2; control1X: 4; control1Y: 17; control2X: 3; control2Y: 9 }
            }
            ShapePath {
                fillColor: icon.live ? icon.tint : "transparent"
                strokeWidth: -1
                startX: 4.6
                startY: 11
                PathQuad { x: 10; y: 11; controlX: 7.3; controlY: 11 + art.roll }
                PathQuad { x: 15.4; y: 11; controlX: 12.7; controlY: 11 - art.roll }
                PathCubic { x: 10; y: 17; control1X: 15.6; control1Y: 14.5; control2X: 13.5; control2Y: 17 }
                PathCubic { x: 4.6; y: 11; control1X: 6.5; control1Y: 17; control2X: 4.4; control2Y: 14.5 }
            }
        }
    }

    // A sound wave; flat while off.
    Component {
        id: waveArt
        Item {
            Row {
                anchors.centerIn: parent
                height: 16
                spacing: 1.6
                Repeater {
                    model: 5
                    Rectangle {
                        required property int index
                        anchors.verticalCenter: parent.verticalCenter
                        width: 2.4
                        radius: 1.2
                        height: icon.moving ? 4 + 11 * icon.swing(index * 0.21, index % 2 + 1) : 3
                        color: icon.tint
                    }
                }
            }
        }
    }

    // A sun whose rays turn slowly.
    Component {
        id: sunArt
        Item {
            Rectangle {
                anchors.centerIn: parent
                width: 6.4 + (icon.running ? 1.4 * icon.swing(0) : 0)
                height: width
                radius: width / 2
                color: icon.tint
            }
            Item {
                anchors.fill: parent
                // An eighth of a turn brings the rays back onto themselves.
                rotation: icon.phase * 45
                Repeater {
                    model: 8
                    Rectangle {
                        required property int index
                        x: 9.25
                        y: 1
                        width: 1.5
                        height: 3
                        radius: 0.75
                        color: icon.tint
                        transform: Rotation { origin.x: 0.75; origin.y: 9; angle: index * 45 }
                    }
                }
            }
        }
    }

    // A speaker with its waves; they stand still and dim at `value` 0, as when muted.
    Component {
        id: speakerArt
        Shape {
            id: art
            readonly property bool sounding: icon.value > 0
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: -1
                fillColor: icon.tint
                startX: 2
                startY: 8
                PathLine { x: 5; y: 8 }
                PathLine { x: 8; y: 5 }
                PathLine { x: 8; y: 15 }
                PathLine { x: 5; y: 12 }
                PathLine { x: 2; y: 12 }
                PathLine { x: 2; y: 8 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeWidth: 1.6
                capStyle: ShapePath.RoundCap
                strokeColor: Qt.alpha(icon.tint, art.sounding ? icon.ripple(1) : 0.2)
                PathAngleArc { centerX: 9.5; centerY: 10; radiusX: 3.5; radiusY: 3.5; startAngle: -50; sweepAngle: 100 }
            }
            ShapePath {
                fillColor: "transparent"
                strokeWidth: 1.6
                capStyle: ShapePath.RoundCap
                strokeColor: Qt.alpha(icon.tint, art.sounding ? icon.ripple(2) : 0.2)
                PathAngleArc { centerX: 9.5; centerY: 10; radiusX: 7; radiusY: 7; startAngle: -50; sweepAngle: 100 }
            }
        }
    }

    // A microphone that fills with what it hears (`value`).
    Component {
        id: micArt
        Item {
            Rectangle {
                x: 7; y: 2; width: 6; height: 10; radius: 3
                color: "transparent"
                border.width: 1.4
                border.color: icon.tint
            }
            Rectangle {
                x: 8.4
                width: 3.2
                radius: 1.6
                height: Math.max(0, Math.min(1, icon.value)) * 7.2
                y: 10.6 - height
                color: icon.tint
            }
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: icon.tint
                    strokeWidth: 1.4
                    PathAngleArc { centerX: 10; centerY: 9; radiusX: 5.5; radiusY: 5.5; startAngle: 0; sweepAngle: 180 }
                    PathMove { x: 10; y: 14.5 }
                    PathLine { x: 10; y: 18 }
                }
            }
        }
    }

    // A disk: its used share (`value`) as a ring round a turning platter.
    Component {
        id: diskArt
        Item {
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "transparent"
                    strokeWidth: 3
                    strokeColor: Qt.alpha(Theme.background, 0.45)
                    PathAngleArc { centerX: 10; centerY: 10; radiusX: 8; radiusY: 8; startAngle: 0; sweepAngle: 360 }
                }
                ShapePath {
                    fillColor: "transparent"
                    strokeWidth: 3
                    strokeColor: icon.tint
                    PathAngleArc {
                        centerX: 10; centerY: 10; radiusX: 8; radiusY: 8
                        startAngle: -90
                        sweepAngle: 360 * Math.max(0, Math.min(1, icon.value))
                    }
                }
            }
            Item {
                anchors.fill: parent
                // A third of a turn brings the three marks back onto themselves.
                rotation: icon.phase * 120
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        x: 8.9
                        y: 4.4
                        width: 2.2
                        height: 2.2
                        radius: 1.1
                        color: Theme.textBright
                        transform: Rotation { origin.x: 1.1; origin.y: 5.6; angle: index * 120 }
                    }
                }
            }
            Rectangle { x: 9; y: 9; width: 2; height: 2; radius: 1; color: Theme.textBright }
        }
    }

    // A fan that turns while it runs.
    Component {
        id: fanArt
        Text {
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: String.fromCodePoint(0xf0210)  // md-fan
            color: icon.tint
            font.family: Theme.iconFont
            font.pixelSize: 15
            rotation: icon.moving ? icon.phase * 360 : 0
        }
    }

    // Something at work: most of a ring, turning.
    Component {
        id: spinnerArt
        Shape {
            preferredRendererType: Shape.CurveRenderer
            rotation: icon.moving ? icon.phase * 720 : 0

            ShapePath {
                fillColor: "transparent"
                strokeColor: icon.tint
                strokeWidth: 2
                capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: 10; centerY: 10; radiusX: 6; radiusY: 6; startAngle: 0; sweepAngle: 250 }
            }
        }
    }

    // Memory as a chip, its cells lighting up in turn as they are read.
    Component {
        id: memoryArt
        Item {
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    x: 5 + index * 3
                    y: 1
                    width: 1
                    height: 18
                    color: Qt.alpha(icon.tint, 0.7)
                }
            }
            Rectangle {
                x: 2
                y: 4
                width: 16
                height: 12
                radius: 2
                color: Theme.background
                border.width: 1
                border.color: icon.tint
            }
            Repeater {
                model: 3
                Rectangle {
                    required property int index
                    x: 5 + index * 4
                    y: 8
                    width: 2
                    height: 4
                    color: Qt.alpha(icon.tint, icon.moving ? 0.25 + 0.75 * icon.swing(-index / 3) : 1)
                }
            }
        }
    }
}
