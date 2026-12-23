// Status readout; a menu name or `clickable` enables hover and click interaction.

import QtQuick
import QtQuick.Layouts

Item {
    id: pill

    property string menu: ""
    readonly property bool opens: menu !== ""

    // A pill can act on its own without opening a menu.
    property bool clickable: false
    readonly property bool interactive: opens || clickable

    // What can be clicked is as high as the bar, for the pointer to hit.
    Layout.fillHeight: interactive
    Layout.alignment: Qt.AlignVCenter

    property string glyph
    property string label
    // Own on-state for clickable pills; menu pills leave this false.
    property bool active: false
    property bool highlighted: false
    property color tint: Theme.primary

    property bool alert: false

    // Colour alone says what a pill is doing: the accent while it is on or
    // its menu is open, brighter under the pointer when a click would act.
    readonly property bool lit: active || highlighted
    readonly property color tone: lit ? Theme.primary
        : interactive && hover.hovered ? Theme.textBright : Theme.warm

    // Further readouts after the label, like one mark per agent session.
    default property alias extra: row.data

    // Every pill reports hover so the chrome's tab can mark it, menu or not.
    readonly property alias hovered: hover.hovered

    signal hoverChanged(bool hovered)
    signal activated()

    // A pill that is not `shown` folds away into its right edge. The fold ends
    // at one pixel, or the tail of the curve leaves a sliver standing.
    property bool shown: true
    visible: shown || implicitWidth > 1

    implicitWidth: shown ? row.implicitWidth + Tokens.padding.medium * 2 : 0
    implicitHeight: Tokens.size.control

    // Smooth changing readouts without pushing neighbouring pills abruptly. No
    // overshoot: dipping below the new width would clip the label's ends, and
    // every pill to the left would bounce.
    Behavior on implicitWidth { Anim { motion: Motion.standard } }

    // A width change wipes the readout in and out.
    Item {
        anchors.fill: parent
        clip: true

        RowLayout {
            id: row
            // Held at the left edge: while the width animates, the readout moves
            // with that edge instead of jumping to the new centre.
            anchors.left: parent.left
            anchors.leftMargin: Tokens.padding.medium
            anchors.verticalCenter: parent.verticalCenter
            spacing: Tokens.spacing.small

            Icon {
                text: pill.glyph
                visible: text !== ""
                color: pill.alert && !pill.lit ? pill.tint : pill.tone

                Behavior on color { CAnim { motion: Motion.fastEffect } }
            }

            Label {
                text: pill.label
                visible: text !== ""
                color: pill.tone

                Behavior on color { CAnim { motion: Motion.fastEffect } }
            }
        }
    }

    HoverHandler {
        id: hover
        cursorShape: pill.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onHoveredChanged: pill.hoverChanged(hovered)
    }

    TapHandler {
        enabled: pill.interactive
        onTapped: pill.activated()
    }
}
