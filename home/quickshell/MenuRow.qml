// A list row in a menu: its text in the accent while `current`, brighter under the pointer, and a
// staggered pop-in each time the menu opens. Rows recreated by a model update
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
    // What the row's text is drawn in unless it is current.
    readonly property color tone: clickable && hoverable && hover.hovered ? Theme.textBright : Ink.text

    signal clicked()

    default property alias content: layout.data

    Layout.fillWidth: true
    Layout.preferredHeight: Tokens.size.row

    function popIn() {
        entry.stop();
        opacity = 0;
        scale = 0.7;
        entry.start();
    }
    Component.onCompleted: if (page.entering) popIn()
    Connections {
        target: row.page
        function onEnteringChanged() { if (row.page.entering) row.popIn(); }
    }

    SequentialAnimation {
        id: entry
        PauseAnimation { duration: row.entryIndex * 40 }
        ParallelAnimation {
            Anim { target: row; property: "opacity"; to: 1; motion: Motion.effect }
            Anim { target: row; property: "scale"; to: 1; motion: Motion.spatial }
        }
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
