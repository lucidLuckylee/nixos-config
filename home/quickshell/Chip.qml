// Compact icon button for menu actions and toggles: a glyph, in the accent
// while it is on.

import QtQuick

Item {
    id: chip

    property string glyph
    property bool active: false
    property bool available: true
    property bool working: false

    signal toggled()

    implicitWidth: Tokens.size.chip
    implicitHeight: Tokens.size.control

    opacity: available ? 1 : 0.35
    Behavior on opacity { Anim { motion: Motion.fastEffect } }

    Icon {
        anchors.centerIn: parent
        text: chip.glyph
        font.pixelSize: Tokens.fontSize.larger
        color: chip.active || tap.pressed ? Ink.mark
            : Qt.alpha(Ink.text, hover.hovered && chip.available ? 1 : 0.8)

        Behavior on color { CAnim { motion: Motion.fastEffect } }
        Pulse on opacity {
            running: chip.working
            period: 1800
            low: 0.35
        }
    }

    HoverHandler {
        id: hover
        enabled: chip.enabled && chip.available
        cursorShape: Qt.PointingHandCursor
    }

    TapHandler {
        id: tap
        enabled: chip.available
        onTapped: chip.toggled()
    }
}
