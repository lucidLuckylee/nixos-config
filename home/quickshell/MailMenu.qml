// The newest mails. A click on one opens it to read. One that asks for a
// click, like a confirmation mail, names where its link leads, and a click
// there opens it; one that brings a calendar invitation can put it into the
// calendar.

import Quickshell
import QtQuick
import QtQuick.Layouts

MenuPage {
    id: menu

    name: "mail"

    readonly property int gap: Tokens.spacing.extraSmall
    readonly property int maxRows: 8
    readonly property var messages: Mail.messages.slice(0, maxRows)

    // The mail that is open to read.
    property var reading: null
    onActiveChanged: {
        if (active) Mail.refreshIfStale();
        else reading = null;
    }

    contentWidth: 560
    contentHeight: reading ? listHeight(maxRows) : listHeight(Math.max(1, messages.length))
    maxContentHeight: listHeight(maxRows)

    function listHeight(n) {
        return Tokens.size.control + n * (Tokens.size.row + gap);
    }

    function age(date, now) {
        const minutes = Math.max(0, Math.floor((now - date.getTime()) / 60000));
        if (minutes < 1) return "now";
        if (minutes < 60) return minutes + "m";
        if (minutes < 24 * 60) return Math.floor(minutes / 60) + "h";
        return Math.floor(minutes / (24 * 60)) + "d";
    }

    function when(invite) {
        return Qt.formatDateTime(new Date(invite.start), invite.allDay ? "ddd dd.MM." : "ddd dd.MM. HH:mm");
    }

    // What can be done with an invitation, as the words of its action; ""
    // where nothing can.
    function action(message) {
        const state = Mail.applied[message.uid];
        if (state === "busy") return "…";
        if (state === "done") return "done";
        const known = Agenda.events.some(e => e.uid === message.invite.uid);
        const failed = state === "failed" ? "failed, again: " : "";
        if (message.invite.method === "CANCEL") return known ? failed + "remove from calendar" : "";
        return failed + (known ? "update in calendar" : "add to calendar");
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
        enabled: menu.active
    }

    // Words that act on a click.
    component Action: Label {
        id: act
        signal triggered()
        color: actHover.hovered ? Theme.textBright : Ink.mark
        HoverHandler {
            id: actHover
            cursorShape: Qt.PointingHandCursor
        }
        TapHandler { onTapped: act.triggered() }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: menu.gap
        visible: menu.reading === null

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
                clickable: true
                onClicked: {
                    // The link has its own handler.
                    if (!jumpHover.hovered) menu.reading = modelData;
                }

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

                Icon {
                    visible: !!row.modelData.invite
                    text: String.fromCodePoint(0xf00f6)  // md-calendar-today
                    color: Ink.dim
                }

                // Where the mail's link leads; a click here opens it.
                RowLayout {
                    visible: row.linked
                    spacing: Tokens.spacing.extraSmall

                    Icon {
                        text: String.fromCodePoint(0xf03cc)  // md-open-in-new
                        color: jumpHover.hovered ? Theme.textBright : Ink.mark
                    }
                    Label {
                        Layout.maximumWidth: 150
                        text: row.modelData.host ?? ""
                        elide: Text.ElideMiddle
                        color: jumpHover.hovered ? Theme.textBright : Ink.mark
                    }

                    HoverHandler {
                        id: jumpHover
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler { onTapped: Mail.open(row.modelData.link) }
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

    // One mail, open to read.
    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.small
        visible: menu.reading !== null

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.size.control
            spacing: Tokens.spacing.extraSmall

            Chip {
                glyph: String.fromCodePoint(0xf0141)  // md-chevron-left
                onToggled: menu.reading = null
            }

            Label {
                Layout.fillWidth: true
                text: menu.reading ? menu.reading.from : ""
                font.pixelSize: Tokens.fontSize.normal
                font.bold: true
                elide: Text.ElideRight
            }

            Label {
                Layout.rightMargin: Tokens.spacing.small
                text: menu.reading ? Qt.formatDateTime(menu.reading.date, "dd.MM. HH:mm") : ""
                color: Ink.dim
            }
        }

        Label {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.small
            Layout.rightMargin: Tokens.spacing.small
            text: menu.reading ? menu.reading.subject : ""
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: Theme.textBright
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.small
            Layout.rightMargin: Tokens.spacing.small
            visible: menu.reading !== null && !!menu.reading.invite
            spacing: Tokens.spacing.small

            Icon {
                text: String.fromCodePoint(0xf00f6)  // md-calendar-today
                color: Ink.dim
            }
            Label {
                Layout.fillWidth: true
                text: parent.visible
                    ? (menu.reading.invite.method === "CANCEL" ? "cancelled: " : "")
                        + menu.when(menu.reading.invite) + "  " + menu.reading.invite.summary
                    : ""
                elide: Text.ElideRight
            }
            Action {
                text: parent.visible ? menu.action(menu.reading) : ""
                visible: text !== ""
                onTriggered: Mail.apply(menu.reading)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.spacing.small
            visible: menu.reading !== null && !!menu.reading.link
            spacing: Tokens.spacing.small

            Icon {
                text: String.fromCodePoint(0xf03cc)  // md-open-in-new
                color: Ink.mark
            }
            Action {
                text: parent.visible ? "open " + menu.reading.host : ""
                onTriggered: Mail.open(menu.reading.link)
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Flickable {
                id: page

                readonly property bool scrollable: contentHeight > height

                anchors.fill: parent
                anchors.leftMargin: Tokens.spacing.small
                anchors.rightMargin: Tokens.spacing.small
                contentHeight: prose.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Connections {
                    target: menu
                    function onReadingChanged() { page.contentY = 0; }
                }

                Label {
                    id: prose
                    width: page.width - Tokens.spacing.small
                    text: menu.reading ? menu.reading.body : ""
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    lineHeight: 1.25
                }
            }

            Rectangle {
                visible: page.scrollable
                anchors.right: parent.right
                y: page.visibleArea.yPosition * parent.height
                width: 2
                height: page.visibleArea.heightRatio * parent.height
                color: Ink.faint
            }
        }
    }
}
