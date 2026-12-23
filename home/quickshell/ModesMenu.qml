// The desktop's switches: zoomed out or the whole screen for the windows,
// translucent windows or opaque ones, and screens that stay awake.

import QtQuick
import QtQuick.Layouts

MenuPage {
    id: menu

    name: "modes"

    readonly property int gap: Tokens.spacing.extraSmall

    contentWidth: 220
    contentHeight: 3 * Tokens.size.row + 2 * gap

    component Switch: MenuRow {
        id: row

        property string glyph
        property string title

        page: menu
        clickable: true

        Icon {
            text: row.glyph
            color: row.current ? Ink.mark : row.tone
        }
        Label {
            Layout.fillWidth: true
            text: row.title
            font.bold: row.current
            color: row.current ? Ink.mark : row.tone
        }
        Label {
            text: row.current ? "on" : "off"
            color: row.current ? Ink.mark : Ink.dim
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: menu.gap

        Switch {
            entryIndex: 0
            glyph: String.fromCodePoint(0xf0293)  // md-fullscreen
            title: "Zoomed out"
            current: Mode.zoomedOut
            onClicked: Mode.toggle()
        }
        Switch {
            entryIndex: 1
            glyph: String.fromCodePoint(0xf05cc)  // md-opacity
            title: "Glass"
            current: Glass.on
            onClicked: Glass.toggle()
        }
        Switch {
            entryIndex: 2
            glyph: String.fromCodePoint(0xf0208)  // md-eye
            title: "Always on"
            current: AlwaysOn.active
            onClicked: AlwaysOn.toggle()
        }
    }
}
