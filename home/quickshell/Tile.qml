// A switch or the door to a list in the control panel: its name from the
// bottom left, a moving icon in the top right. On, it is in the accent;
// opened, it is under the lit block with the cut corner.

import QtQuick

Item {
    id: tile

    property string title
    property string sub
    property string icon
    property real iconValue: 1
    property bool on: false
    property bool opened: false
    property bool available: true

    signal clicked()

    implicitHeight: 44
    opacity: available ? 1 : 0.4

    readonly property color ink: opened ? Ink.marked : on ? Ink.mark : Ink.text

    Rectangle {
        anchors.fill: parent
        radius: Tokens.rounding.small
        color: Qt.alpha(Theme.background, hover.hovered && tile.available ? 0.55 : 0.35)
        Behavior on color { CAnim { motion: Motion.fastEffect } }
    }

    Cut {
        anchors.fill: parent
        shown: tile.opened
    }

    HudIcon {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: 6
        anchors.topMargin: 3
        kind: tile.icon
        tint: tile.ink
        live: tile.on
        value: tile.iconValue
    }

    Label {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: subText.top
        anchors.leftMargin: 10
        anchors.rightMargin: 30
        text: tile.title
        color: tile.ink
        font.bold: tile.on || tile.opened
        elide: Text.ElideRight
        Behavior on color { CAnim { motion: Motion.fastEffect } }
    }
    Label {
        id: subText
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 10
        anchors.rightMargin: 8
        anchors.bottomMargin: 4
        text: tile.sub
        color: Qt.alpha(tile.opened ? Ink.marked : Ink.text, 0.75)
        font.pixelSize: 9
        elide: Text.ElideRight
    }

    HoverHandler {
        id: hover
        cursorShape: tile.available ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
    TapHandler {
        enabled: tile.available
        onTapped: tile.clicked()
    }
}
