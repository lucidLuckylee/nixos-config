// Where something is typed: a line under it, no box.

import QtQuick

Item {
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Qt.alpha(Ink.text, 0.6)
    }
}
