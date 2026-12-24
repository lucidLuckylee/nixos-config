// A list row in a menu: its text in the accent while `current`, brighter under the pointer, under the
// lit block while `selected`, and a
// staggered fade-in each time the menu opens. Rows recreated by a model update
// while the menu is already open appear in place instead of popping in again.

import QtQuick
import QtQuick.Layouts

Item {
    id: row

    // The MenuPage this row lives in; its `entering` window drives the pop-in.
    required property var page
    property int entryIndex: 0

    property bool current: false
    property bool hoverable: true
    // A clickable row reports clicks anywhere on it.
    property bool clickable: false
    readonly property alias hovered: hover.hovered
    // Picked with the keyboard.
    property bool selected: false
    // What the row's text is drawn in unless it is current.
    readonly property color tone:
        selected ? Ink.marked : clickable && hoverable && hover.hovered ? Theme.textBright : Ink.text

    signal clicked()

    default property alias content: layout.data

    Layout.fillWidth: true
    Layout.preferredHeight: Tokens.size.row

    function popIn() {
        entry.stop();
        opacity = 0;
        entry.start();
    }
    Component.onCompleted: if (page.entering) popIn()
    Connections {
        target: row.page
        function onEnteringChanged() { if (row.page.entering) row.popIn(); }
    }

    SequentialAnimation {
        id: entry
        PauseAnimation { duration: row.entryIndex * 25 }
        Anim { target: row; property: "opacity"; to: 1; motion: Motion.effect }
    }

    // Picked: a button under the lit block with the cut corner.
    Rectangle {
        anchors.fill: parent
        visible: row.selected
        radius: 6
        color: Ink.paper
    }
    Cut {
        anchors.fill: parent
        radius: 6
        corner: 13
        shown: row.selected
        running: row.page.active
    }

    HoverHandler {
        id: hover
        cursorShape: row.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
    TapHandler {
        enabled: row.clickable
        onTapped: row.clicked()
    }

    RowLayout {
        id: layout
        anchors.fill: parent
        anchors.leftMargin: Tokens.spacing.small
        anchors.rightMargin: Tokens.spacing.small
        spacing: Tokens.spacing.small
    }
}
