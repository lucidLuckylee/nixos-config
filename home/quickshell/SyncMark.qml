// Fetches again on a click: it turns while that runs and is in the alarm
// colour after it failed.

import QtQuick

Item {
    id: mark

    property bool working: false
    property bool failed: false

    signal triggered()

    implicitWidth: Tokens.size.chip
    implicitHeight: Tokens.size.control

    Icon {
        id: glyph
        anchors.centerIn: parent
        text: String.fromCodePoint(
            mark.failed ? 0xf04e7    // md-sync-alert
                        : 0xf04e6)   // md-sync
        font.pixelSize: Tokens.fontSize.larger
        color: mark.failed ? Theme.hot : mark.working ? Ink.mark
            : hover.hovered ? Theme.textBright : Ink.text
        Behavior on color { CAnim { motion: Motion.fastEffect } }

        RotationAnimation on rotation {
            running: mark.working && mark.visible
            from: 360
            to: 0
            duration: 1400
            loops: Animation.Infinite
            // Come to rest upright.
            onRunningChanged: if (!running) glyph.rotation = 0
        }
    }

    HoverHandler {
        id: hover
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        enabled: !mark.working
        onTapped: mark.triggered()
    }
}
