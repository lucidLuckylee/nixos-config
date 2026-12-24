// The newest mails. A click on one opens it in place, under its line, and
// the same click closes it. One that asks for a click, like a confirmation
// mail, names where its link leads, and a click there opens it; one that
// brings a calendar invitation can put it into the calendar.
//
// Keys: j/k or the arrows move through the list and scroll an open mail,
// Enter, l or Right opens the picked mail and Enter runs the lit button of an
// open one, h, Left or Escape closes it, Tab moves between its buttons, and
// 1 to 4 pick what is listed.

import Quickshell
import QtQuick
import QtQuick.Layouts

MenuPage {
    id: menu

    name: "mail"

    readonly property int gap: Tokens.spacing.extraSmall
    readonly property int maxRows: 8
    readonly property int headHeight: 44

    // What is listed: "all", "unread", "links" or "invites".
    property string filter: "all"
    readonly property var filters: ["all", "unread", "links", "invites"]
    onFilterChanged: {
        reading = null;
        cursor = -1;
    }
    readonly property var messages: Mail.messages.filter(m =>
        filter === "unread" ? m.unseen : filter === "links" ? !!m.link
            : filter === "invites" ? !!m.invite : true).slice(0, maxRows)

    // The mail that is open to read.
    property var reading: null
    onActiveChanged: {
        if (active) Mail.refreshIfStale();
        else {
            reading = null;
            filter = "all";
        }
        cursor = -1;
    }
    onReadingChanged: act = 0
    function toggle(message) {
        reading = reading && reading.uid === message.uid ? null : message;
    }

    // The row picked with the keyboard; none until a key is used.
    property int cursor: -1
    // What an open mail offers, and which of it Enter runs.
    readonly property var actions: {
        if (!reading) return [];
        const offered = [];
        if (reading.invite && !["", "…", "done"].includes(action(reading))) offered.push("invite");
        if (reading.link) offered.push("link", "copy");
        return offered;
    }
    property int act: 0
    readonly property string focusedAction: actions[Math.min(act, actions.length - 1)] ?? ""

    function run(what) {
        if (what === "invite") Mail.apply(reading);
        else if (what === "link") Mail.open(reading.link);
        else if (what === "copy") Quickshell.clipboardText = reading.link;
    }

    function key(event) {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return false;
        const k = event.key;
        const down = k === Qt.Key_J || k === Qt.Key_Down;
        const up = k === Qt.Key_K || k === Qt.Key_Up;
        const enter = k === Qt.Key_Return || k === Qt.Key_Enter;

        if (k >= Qt.Key_1 && k <= Qt.Key_4) {
            filter = filters[k - Qt.Key_1];
            return true;
        }

        if (reading) {
            if (k === Qt.Key_Escape || k === Qt.Key_H || k === Qt.Key_Left) {
                reading = null;
            } else if (down || up) {
                scroll = Math.max(0, Math.min(bodyHeight - bodyShown, scroll + (down ? 48 : -48)));
            } else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
                const n = actions.length;
                if (n > 0) act = (Math.min(act, n - 1) + (k === Qt.Key_Tab ? 1 : n - 1)) % n;
            } else if (enter) {
                if (focusedAction !== "") run(focusedAction);
                else reading = null;
            } else {
                return false;
            }
            return true;
        }

        const n = messages.length;
        if (n === 0) return false;
        if (down || k === Qt.Key_Tab) cursor = k === Qt.Key_Tab ? (cursor + 1) % n : Math.min(n - 1, cursor + 1);
        else if (up || k === Qt.Key_Backtab) cursor = cursor <= 0 ? (k === Qt.Key_Backtab ? n - 1 : 0) : cursor - 1;
        else if (enter || k === Qt.Key_L || k === Qt.Key_Right) {
            cursor = Math.max(0, Math.min(n - 1, cursor));
            reading = messages[cursor];
        } else return false;
        return true;
    }

    // An open mail's text, measured here so that the panel knows how far to grow.
    readonly property int bodyWidth: contentWidth - 2 * Tokens.spacing.medium
    readonly property int bodyLimit: 176
    Label {
        id: measure
        visible: false
        width: menu.bodyWidth
        text: menu.reading ? menu.reading.body : ""
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        lineHeight: 1.25
    }
    readonly property real bodyHeight: measure.implicitHeight
    readonly property real bodyShown: Math.min(bodyLimit, bodyHeight)
    // How far an open mail's text is scrolled.
    property real scroll: 0
    Connections {
        target: menu
        function onReadingChanged() { menu.scroll = 0; }
    }

    readonly property int inviteHeight: 24
    readonly property int actionsHeight: 34
    readonly property real openHeight: !reading ? 0
        : 6 + (reading.invite ? inviteHeight : 0) + bodyShown + (actions.length > 0 ? actionsHeight : 0) + 8

    contentWidth: 560
    contentHeight: headHeight + gap + Math.max(1, messages.length) * (Tokens.size.row + gap) + openHeight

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

    // Unread mail breathes.
    property real breath: 1
    Pulse on breath {
        running: menu.active && Mail.unseen > 0
        period: 2000
        low: 0.45
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: menu.gap

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: menu.headHeight
            spacing: Tokens.spacing.large

            Readout {
                value: String(Mail.unseen).padStart(2, "0")
                caption: "unread"
                size: 22
                tint: Mail.unseen > 0 ? Ink.mark : Theme.textBright
            }
            Readout {
                value: String(Mail.messages.length).padStart(2, "0")
                caption: "inbox"
                size: 22
            }
            Item { Layout.fillWidth: true }
            RowLayout {
                Layout.alignment: Qt.AlignTop
                spacing: Tokens.spacing.small

                Repeater {
                    model: menu.filters

                    HudButton {
                        required property string modelData
                        text: modelData.charAt(0).toUpperCase() + modelData.slice(1)
                        focused: menu.filter === modelData
                        running: menu.active
                        onClicked: menu.filter = modelData
                    }
                }
                SyncMark {
                    working: Mail.syncing
                    failed: Mail.failed
                    onTriggered: Mail.refresh()
                }
            }
        }

        Repeater {
            model: menu.messages

            ColumnLayout {
                id: entry

                required property var modelData
                required property int index

                readonly property bool opened: menu.reading !== null && menu.reading.uid === modelData.uid

                Layout.fillWidth: true
                spacing: 0

                MenuRow {
                    id: row

                    readonly property bool linked: !!entry.modelData.link
                    readonly property bool fresh: entry.modelData.unseen && !selected

                    page: menu
                    entryIndex: entry.index
                    current: entry.modelData.unseen
                    selected: entry.opened || entry.index === menu.cursor
                    clickable: true
                    onClicked: {
                        // The link has its own handler.
                        if (jumpHover.hovered) return;
                        menu.toggle(entry.modelData);
                        menu.cursor = menu.reading ? entry.index : -1;
                    }

                    Icon {
                        text: String.fromCodePoint(
                            entry.modelData.unseen ? 0xf01ee    // md-email
                                                   : 0xf01ef)   // md-email-open
                        color: row.selected ? Ink.marked : row.fresh ? Ink.mark : Ink.dim
                        opacity: row.fresh ? menu.breath : 1
                    }

                    Label {
                        Layout.preferredWidth: 126
                        text: entry.modelData.from
                        font.bold: row.current || row.selected
                        elide: Text.ElideRight
                        color: row.fresh ? Ink.mark : row.tone
                    }

                    Label {
                        Layout.fillWidth: true
                        text: entry.modelData.subject
                        elide: Text.ElideRight
                        color: row.fresh ? Ink.mark : Qt.alpha(row.tone, row.selected ? 1 : 0.85)
                    }

                    Icon {
                        visible: !!entry.modelData.invite
                        text: String.fromCodePoint(0xf00f6)  // md-calendar-today
                        color: row.selected ? Ink.marked : Ink.mark
                        opacity: row.selected ? 1 : menu.breath
                    }

                    // Where the mail's link leads; a click here opens it.
                    RowLayout {
                        visible: row.linked && !entry.opened
                        spacing: Tokens.spacing.extraSmall

                        readonly property color ink: row.selected ? Ink.marked
                            : jumpHover.hovered ? Theme.textBright : Ink.mark

                        Icon {
                            text: String.fromCodePoint(0xf03cc)  // md-open-in-new
                            color: parent.ink
                        }
                        Label {
                            Layout.maximumWidth: 150
                            text: entry.modelData.host ?? ""
                            elide: Text.ElideMiddle
                            color: parent.ink
                        }

                        HoverHandler {
                            id: jumpHover
                            cursorShape: Qt.PointingHandCursor
                        }
                        TapHandler { onTapped: Mail.open(entry.modelData.link) }
                    }

                    Label {
                        Layout.preferredWidth: 28
                        Layout.rightMargin: row.selected ? 6 : 0
                        horizontalAlignment: Text.AlignRight
                        text: menu.age(entry.modelData.date, clock.date.getTime())
                        color: row.selected ? Ink.marked : Ink.dim
                    }
                }

                // The mail, opened in place.
                Item {
                    id: inside

                    property real shown: entry.opened ? menu.openHeight : 0
                    Behavior on shown {
                        id: opening
                        Anim { motion: opening.targetValue > inside.shown ? Motion.fastSpatial : Motion.standard }
                    }

                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(0, shown)
                    visible: shown > 0.5
                    clip: true

                    Column {
                        x: Tokens.spacing.medium
                        y: 6
                        width: menu.bodyWidth
                        opacity: entry.opened ? 1 : 0
                        Behavior on opacity { Anim { motion: Motion.fastEffect } }

                        RowLayout {
                            visible: !!entry.modelData.invite
                            width: parent.width
                            height: menu.inviteHeight
                            spacing: Tokens.spacing.small

                            Icon {
                                text: String.fromCodePoint(0xf00f6)  // md-calendar-today
                                color: Ink.mark
                            }
                            Label {
                                Layout.fillWidth: true
                                text: parent.visible
                                    ? (entry.modelData.invite.method === "CANCEL" ? "cancelled: " : "")
                                        + menu.when(entry.modelData.invite) + "  " + entry.modelData.invite.summary
                                    : ""
                                font.bold: true
                                elide: Text.ElideRight
                                color: Ink.mark
                            }
                            Label {
                                readonly property string state: parent.visible ? menu.action(entry.modelData) : ""
                                visible: state === "…" || state === "done"
                                text: state === "done" ? "in the calendar" : "working…"
                                color: Ink.dim
                            }
                        }

                        Item {
                            width: parent.width
                            height: menu.bodyShown

                            Flickable {
                                id: body

                                anchors.fill: parent
                                contentHeight: prose.implicitHeight
                                contentY: entry.opened ? menu.scroll : 0
                                onMovementEnded: if (entry.opened) menu.scroll = contentY
                                boundsBehavior: Flickable.StopAtBounds
                                clip: true

                                Label {
                                    id: prose
                                    width: body.width
                                    // Only the open mail lays its text out.
                                    text: inside.visible ? entry.modelData.body : ""
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    lineHeight: 1.25
                                    color: Theme.textBright
                                }
                            }

                            // More below: the text fades out.
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 18
                                visible: body.contentHeight - body.contentY - body.height > 2
                                gradient: Gradient {
                                    GradientStop { position: 0; color: "transparent" }
                                    GradientStop { position: 1; color: Qt.alpha(Theme.background, 0.5) }
                                }
                            }
                        }

                        Item {
                            visible: entry.opened && menu.actions.length > 0
                            width: parent.width
                            height: menu.actionsHeight

                            Row {
                                anchors.bottom: parent.bottom
                                spacing: Tokens.spacing.small

                                Repeater {
                                    model: entry.opened ? menu.actions : []

                                    HudButton {
                                        required property string modelData
                                        text: modelData === "invite" ? menu.action(entry.modelData)
                                            : modelData === "link" ? "open " + entry.modelData.host : "copy link"
                                        focused: menu.focusedAction === modelData
                                        running: menu.active
                                        onClicked: menu.run(modelData)
                                    }
                                }
                            }
                        }
                    }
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
