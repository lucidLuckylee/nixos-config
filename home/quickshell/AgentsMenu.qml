// Pi sessions: what each is doing and for how long. Clicking one focuses its terminal.

import Quickshell
import QtQuick
import QtQuick.Layouts

MenuPage {
    id: menu

    name: "agents"

    readonly property int gap: Tokens.spacing.small
    readonly property int maxRows: 8
    readonly property var sessions: Agents.sessions.slice(0, maxRows)

    contentWidth: 480
    contentHeight: listHeight(Math.max(1, sessions.length))
    maxContentHeight: listHeight(maxRows)

    function listHeight(n) {
        return n * Tokens.size.row + (n - 1) * gap;
    }

    function folder(session) {
        return session.cwd.split("/").pop();
    }

    // How long the session has been in its state, as of `now`.
    function age(session, now) {
        const seconds = Math.max(0, Math.floor((now - session.since) / 1000));
        if (seconds < 60) return seconds + "s";
        const minutes = Math.floor(seconds / 60);
        if (minutes < 60) return minutes + "m";
        return Math.floor(minutes / 60) + "h " + String(minutes % 60).padStart(2, "0") + "m";
    }

    // Count the seconds only while the menu shows them.
    SystemClock {
        id: clock
        precision: SystemClock.Seconds
        enabled: menu.active
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: menu.gap

        Repeater {
            model: menu.sessions

            MenuRow {
                id: row

                required property var modelData
                required property int index

                readonly property string status: modelData.state
                readonly property color ink: status === "error" ? Theme.hot
                    : current ? Theme.warm : Theme.background

                page: menu
                entryIndex: index
                // The frame marks the sessions that wait for an answer.
                current: status === "waiting"
                clickable: !!modelData.window
                onClicked: Agents.focus(modelData)

                Icon {
                    text: Agents.glyph(row.status)
                    color: row.ink
                    opacity: row.status === "working" ? Agents.beat : 1
                }

                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.spacing.extraSmall
                    text: row.modelData.name
                    elide: Text.ElideRight
                    color: row.current ? Theme.primary : Theme.background
                }

                // A session without a name already goes by its folder.
                Label {
                    readonly property string folder: menu.folder(row.modelData)
                    Layout.maximumWidth: 120
                    visible: folder !== row.modelData.name
                    text: folder
                    elide: Text.ElideMiddle
                    color: Qt.alpha(row.current ? Theme.primary : Theme.background, 0.6)
                }

                Label {
                    Layout.preferredWidth: 96
                    Layout.rightMargin: Tokens.spacing.extraSmall
                    horizontalAlignment: Text.AlignRight
                    text: row.status + " " + menu.age(row.modelData, clock.date.getTime())
                    color: row.ink
                }
            }
        }

        Label {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.size.row
            verticalAlignment: Text.AlignVCenter
            visible: menu.sessions.length === 0
            color: Qt.alpha(Theme.background, 0.7)
            text: "no sessions"
        }

        Item { Layout.fillHeight: true }
    }
}
