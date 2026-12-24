// What marks a button as opened or focused: a lit block over it with its
// bottom right corner cut away, so that the button shows under it there. It
// breathes while it is shown.

import QtQuick
import QtQuick.Shapes

Shape {
    id: cut

    property bool shown: false
    property real radius: Tokens.rounding.small
    property real corner: 18
    property color fill: Ink.mark
    property bool running: true

    opacity: shown ? 1 : 0
    scale: shown ? 1 : 0.92
    visible: opacity > 0
    Behavior on opacity { Anim { motion: Motion.fastEffect } }
    Behavior on scale { Anim { motion: Motion.fastSpatial } }

    property real breath: 1
    SequentialAnimation on breath {
        running: cut.shown && cut.running && cut.visible
        loops: Animation.Infinite
        NumberAnimation { to: 0.82; duration: 1200; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1; duration: 1200; easing.type: Easing.InOutSine }
    }

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        fillColor: Qt.alpha(cut.fill, cut.breath)
        strokeWidth: -1

        startX: cut.radius
        startY: 0
        PathLine { x: cut.width - cut.radius; y: 0 }
        PathArc { x: cut.width; y: cut.radius; radiusX: cut.radius; radiusY: cut.radius }
        PathLine { x: cut.width; y: cut.height - cut.corner }
        PathLine { x: cut.width - cut.corner; y: cut.height }
        PathLine { x: cut.radius; y: cut.height }
        PathArc { x: 0; y: cut.height - cut.radius; radiusX: cut.radius; radiusY: cut.radius }
        PathLine { x: 0; y: cut.radius }
        PathArc { x: cut.radius; y: 0; radiusX: cut.radius; radiusY: cut.radius }
    }
}
