// A level as a liquid in a vessel with round ends: the surface rolls and
// bubbles rise through it (liquid.frag). Lying down it is a meter, upright a
// tank. It only moves while `running`, which costs a repaint every frame.

import QtQuick

Item {
    id: liquid

    property real level: 0
    property bool upright: false
    // Held by the pointer: the level follows it at once and the surface rolls higher.
    property bool held: false
    property real stir: held ? 1 : 0
    property color tint: Ink.text
    property bool running: true
    property real radius: Math.min(width, height) / 2

    Behavior on level {
        enabled: !liquid.held
        Anim { motion: Motion.effect }
    }
    Behavior on stir { Anim { motion: Motion.slowEffect } }

    property real time: 0
    NumberAnimation on time {
        from: 0
        to: 3600
        duration: 3600000
        loops: Animation.Infinite
        running: liquid.running && liquid.visible
    }

    ShaderEffect {
        anchors.fill: parent

        readonly property vector2d size: Qt.vector2d(width, height)
        readonly property real level: Math.max(0, Math.min(1, liquid.level))
        readonly property real upright: liquid.upright ? 1 : 0
        readonly property real time: liquid.time
        readonly property real stir: liquid.stir
        readonly property real radius: liquid.radius
        readonly property color tint: liquid.tint
        readonly property color back: Qt.alpha(Theme.background, 0.45)
        readonly property color spark: Theme.textBright

        fragmentShader: Qt.resolvedUrl("liquid.frag.qsb")
    }

    Rectangle {
        anchors.fill: parent
        radius: liquid.radius
        color: "transparent"
        border.width: 1
        border.color: Qt.alpha(Theme.textBright, 0.5)
    }
}
