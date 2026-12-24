// A reading as a big numeral with its unit beside it and a small caption below.

import QtQuick

Item {
    id: readout

    property string value
    property string unit
    property string caption
    property color tint: Theme.textBright
    property color ink: Ink.text
    property int size: 20

    implicitWidth: Math.max(number.width + unitText.width + 3, captionText.width)
    implicitHeight: size + 12

    Text {
        id: number
        text: readout.value
        color: readout.tint
        font.family: Theme.fontFamily
        font.pixelSize: readout.size
        font.bold: true
    }
    Text {
        id: unitText
        anchors.left: number.right
        anchors.leftMargin: 3
        anchors.baseline: number.baseline
        text: readout.unit
        color: readout.ink
        font.family: Theme.fontFamily
        font.pixelSize: Tokens.fontSize.small
    }
    Text {
        id: captionText
        anchors.bottom: parent.bottom
        text: readout.caption.toUpperCase()
        color: Qt.alpha(readout.ink, 0.8)
        font.family: Theme.fontFamily
        font.pixelSize: 9
        font.letterSpacing: 1
    }
}
