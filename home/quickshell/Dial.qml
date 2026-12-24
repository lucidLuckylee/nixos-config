// A half-round gauge with a needle that never quite rests: the temperature.

import QtQuick

Item {
    id: dial

    property real level: 0
    property bool running: true

    implicitWidth: 104
    implicitHeight: 56

    readonly property real reach: 50
    readonly property real centerX: width / 2
    readonly property real centerY: height - 4

    property real phase: 0
    NumberAnimation on phase {
        from: 0
        to: 1
        duration: 5000
        loops: Animation.Infinite
        running: dial.running && dial.visible
    }

    Repeater {
        model: 21

        Rectangle {
            required property int index
            readonly property bool major: index % 5 === 0

            x: dial.centerX - width / 2
            y: dial.centerY - dial.reach
            width: 1
            height: major ? 9 : 5
            color: Qt.alpha(index >= 17 ? Theme.hot : Ink.text, major ? 0.9 : 0.45)
            transform: Rotation { origin.x: 0.5; origin.y: dial.reach; angle: -90 + index * 9 }
        }
    }

    Rectangle {
        x: dial.centerX - 1
        y: dial.centerY - (dial.reach - 12)
        width: 2
        height: dial.reach - 12
        color: Ink.mark
        transform: Rotation {
            origin.x: 1
            origin.y: dial.reach - 12
            angle: -90 + 180 * Math.max(0, Math.min(1, dial.shown))
                + (dial.running ? 2.5 * Math.sin(dial.phase * 2 * Math.PI) + 1.2 * Math.sin(dial.phase * 6 * Math.PI) : 0)
        }
    }
    Rectangle {
        x: dial.centerX - 3
        y: dial.centerY - 3
        width: 6
        height: 6
        radius: 3
        color: Ink.mark
    }

    property real shown: level
    Behavior on shown { Anim { motion: Motion.slowSpatial } }
}
