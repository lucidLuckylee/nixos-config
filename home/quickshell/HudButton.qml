// A button with words on it: a rounded rectangle, under the lit block with
// the cut corner while it is `focused`, which is what is chosen or what
// Enter runs.

import QtQuick

Item {
    id: button

    property string text
    property bool focused: false
    property bool available: true
    property bool running: true

    signal clicked()

    implicitWidth: Math.ceil(label.implicitWidth) + 20
    implicitHeight: Tokens.size.control
    opacity: available ? 1 : 0.45

    Rectangle {
        anchors.fill: parent
        radius: 6
        color: Qt.alpha(Theme.background, hover.hovered ? 0.55 : 0.35)
        Behavior on color { CAnim { motion: Motion.fastEffect } }
    }
    Cut {
        anchors.fill: parent
        radius: 6
        corner: 10
        shown: button.focused
        running: button.running
    }
    Label {
        id: label
        anchors.centerIn: parent
        text: button.text
        font.bold: button.focused
        color: button.focused ? Ink.marked : hover.hovered ? Theme.textBright : Ink.text
        Behavior on color { CAnim { motion: Motion.fastEffect } }
    }

    HoverHandler {
        id: hover
        enabled: button.available
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        enabled: button.available
        onTapped: button.clicked()
    }
}
