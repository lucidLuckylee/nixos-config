// Levels as columns of cells, like an equaliser: one column per CPU thread.
// The top cells are in the alarm colour.

import QtQuick

Row {
    id: equaliser

    // Each between 0 and 1.
    property var levels: []
    property int cells: 8
    property int cellWidth: 10
    property int cellHeight: 4
    // One colour for every lit cell, where the alarm colour would not show.
    property color tint: "transparent"

    spacing: Math.max(2, Math.round(cellWidth / 2))

    Repeater {
        model: equaliser.levels

        Column {
            id: column

            required property real modelData
            // A thread that does anything at all shows one cell.
            readonly property int lit: modelData > 0.01
                ? Math.max(1, Math.round(modelData * equaliser.cells)) : 0

            spacing: 2

            Repeater {
                model: equaliser.cells

                Rectangle {
                    required property int index
                    readonly property int rank: equaliser.cells - 1 - index
                    readonly property bool on: rank < column.lit

                    width: equaliser.cellWidth
                    height: equaliser.cellHeight
                    color: !on ? Qt.alpha(Theme.background, 0.45)
                        : equaliser.tint.a > 0 ? equaliser.tint
                        : rank >= equaliser.cells - 2 ? Theme.hot : Ink.text

                    Behavior on color { CAnim { motion: Motion.fastEffect } }
                }
            }
        }
    }
}
