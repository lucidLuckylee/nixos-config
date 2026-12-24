// gpg-agent passphrase prompt. Enter or `unlock` answers, Escape or `cancel` cancels.

import QtQuick
import QtQuick.Layouts

MenuPage {
    id: menu

    name: "pinentry"

    readonly property int gap: Tokens.spacing.small

    contentWidth: 360
    contentHeight: column.implicitHeight
    maxContentHeight: 240

    // Never keep a typed passphrase past its prompt.
    onActiveChanged: {
        field.text = "";
        if (active) field.forceActiveFocus();
    }

    ColumnLayout {
        id: column
        width: parent.width
        spacing: menu.gap

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            Icon {
                Layout.leftMargin: Tokens.spacing.small
                text: String.fromCodePoint(0xf033e)  // md-lock
                font.pixelSize: Tokens.fontSize.large
                color: Ink.mark
                Pulse on opacity {
                    running: menu.active
                    period: 2000
                    low: 0.45
                }
            }
            Label {
                Layout.fillWidth: true
                text: (Pinentry.title || "gpg-agent").toUpperCase()
                font.bold: true
                font.letterSpacing: 1
                color: Theme.textBright
                elide: Text.ElideRight
            }
        }

        Label {
            Layout.fillWidth: true
            visible: text !== ""
            text: Pinentry.description
            leftPadding: Tokens.spacing.small
            wrapMode: Text.Wrap
        }

        Label {
            Layout.fillWidth: true
            visible: text !== ""
            text: Pinentry.error
            leftPadding: Tokens.spacing.small
            wrapMode: Text.Wrap
            color: Theme.hot
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.size.row
            radius: Tokens.rounding.small
            color: Ink.paper
            border.width: 1
            border.color: Qt.alpha(Ink.mark, field.activeFocus ? 0.8 : 0.3)

            TextInput {
                id: field
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Tokens.spacing.medium
                anchors.rightMargin: Tokens.spacing.medium
                anchors.verticalCenter: parent.verticalCenter
                clip: true

                echoMode: TextInput.Password
                color: Theme.textBright
                selectionColor: Ink.mark
                selectedTextColor: Ink.marked
                font.family: Theme.fontFamily
                font.pixelSize: Tokens.fontSize.small

                function submit() {
                    const pin = text;
                    text = "";
                    Pinentry.answer(pin);
                }
                Keys.onReturnPressed: submit()
                Keys.onEnterPressed: submit()
                Keys.onEscapePressed: Pinentry.cancel()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            HudButton {
                text: "unlock"
                focused: true
                running: menu.active
                onClicked: field.submit()
            }
            HudButton {
                text: "cancel"
                running: menu.active
                onClicked: Pinentry.cancel()
            }
            Item { Layout.fillWidth: true }
        }
    }
}
