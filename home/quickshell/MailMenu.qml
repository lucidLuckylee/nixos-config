// The newest mails. One that asks for a click, like a confirmation mail,
// names where its link leads, and a click on the row opens it.

import Quickshell
import QtQuick
import QtQuick.Layouts

MenuPage {
    id: menu

    name: "mail"

    readonly property int gap: Tokens.spacing.extraSmall
    readonly property int maxRows: 8
    readonly property var messages: Mail.messages.slice(0, maxRows)

    contentWidth: 560
    contentHeight: listHeight(Math.max(1, messages.length))
    maxContentHeight: listHeight(maxRows)

    function listHeight(n) {
        return Tokens.size.control + n * (Tokens.size.row + gap);
    }

    onActiveChanged: if (active) Mail.refreshIfStale()

    function age(date, now) {
        const minutes = Math.max(0, Math.floor((now - date.getTime()) / 60000));
        if (minutes < 1) return "now";
        if (minutes < 60) return minutes + "m";
        if (minutes < 24 * 60) return Math.floor(minutes / 60) + "h";
        return Math.floor(minutes / (24 * 60)) + "d";
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
        enabled: menu.active
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: menu.gap

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.size.control

            Label {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.spacing.small
                text: "Mail" + (Mail.unseen > 0 ? "  ·  " + Mail.unseen + " unread" : "")
                font.pixelSize: Tokens.fontSize.normal
                font.bold: true
            }

            Chip {
                glyph: String.fromCodePoint(
                    Mail.failed ? 0xf04e7    // md-sync-alert
                                : 0xf04e6)   // md-sync
                available: !Mail.syncing
                working: Mail.syncing
                onToggled: Mail.refresh()
            }
        }

        Repeater {
            model: menu.messages

            MenuRow {
                id: row

                required property var modelData
                required property int index

                readonly property bool linked: !!modelData.link

                page: menu
                entryIndex: index
                current: modelData.unseen
                clickable: linked
                onClicked: Mail.open(modelData.link)

                Label {
                    Layout.preferredWidth: 130
                    text: row.modelData.from
                    font.bold: row.current
                    elide: Text.ElideRight
                    color: row.current ? Ink.mark : row.tone
                }

                Label {
                    Layout.fillWidth: true
                    text: row.modelData.subject
                    elide: Text.ElideRight
                    color: row.current ? Ink.mark : Qt.alpha(row.tone, 0.85)
                }

                // Where a click on the row leads.
                Icon {
                    visible: row.linked
                    text: String.fromCodePoint(0xf0337)  // md-link
                    color: Ink.mark
                }
                Label {
                    Layout.maximumWidth: 150
                    visible: row.linked
                    text: row.modelData.host ?? ""
                    elide: Text.ElideMiddle
                    color: Ink.mark
                }

                Label {
                    Layout.preferredWidth: 28
                    horizontalAlignment: Text.AlignRight
                    text: menu.age(row.modelData.date, clock.date.getTime())
                    color: Ink.dim
                }
            }
        }

        Label {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.size.row
            verticalAlignment: Text.AlignVCenter
            leftPadding: Tokens.spacing.small
            visible: menu.messages.length === 0
            color: Ink.dim
            text: Mail.failed ? "sync failed" : Mail.syncing ? "loading…" : "no mail"
        }

        Item { Layout.fillHeight: true }
    }
}
