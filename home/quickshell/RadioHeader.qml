// Menu header for a radio: its name on the left, and on the right the power
// button and, while the radio is on, the one that scans.

import QtQuick
import QtQuick.Layouts

RowLayout {
    id: header

    property string title
    property string onGlyph
    property string offGlyph
    property bool live: false
    property bool available: true
    property bool scanning: false

    signal powerToggled()
    signal scanToggled()

    Layout.fillWidth: true
    Layout.preferredHeight: Tokens.size.control
    spacing: Tokens.spacing.extraSmall

    Label {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.spacing.small
        text: header.title
        font.pixelSize: Tokens.fontSize.normal
        font.bold: true
        color: Qt.alpha(Ink.text, header.live ? 1 : 0.78)
        elide: Text.ElideRight
    }

    Chip {
        // Chip animates its own opacity.
        opacity: header.live ? 1 : 0
        visible: opacity > 0

        glyph: String.fromCodePoint(0xf0349)  // md-magnify
        active: header.scanning
        available: header.live
        working: header.scanning
        onToggled: header.scanToggled()
    }

    Chip {
        glyph: header.live ? header.onGlyph : header.offGlyph
        active: header.live
        available: header.available
        onToggled: header.powerToggled()
    }
}
