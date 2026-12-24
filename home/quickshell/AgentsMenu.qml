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
    readonly property int headHeight: 44
    contentHeight: headHeight + gap + listHeight(Math.max(1, sessions.length))
    maxContentHeight: headHeight + gap + listHeight(maxRows)

    function listHeight(n) {
        return n * Tokens.size.row + (n - 1) * gap;
    }

    function count(state) {
        return String(Agents.sessions.filter(s => s.state === state).length).padStart(2, "0");
    }
    readonly property bool asked: Agents.sessions.some(s => s.state === "waiting")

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

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: menu.headHeight
            spacing: Tokens.spacing.large

            Readout {
                value: String(Agents.sessions.length).padStart(2, "0")
                caption: Agents.sessions.length === 1 ? "session" : "sessions"
                size: 22
            }
            Readout {
                value: menu.count("working")
                caption: "working"
                size: 22
                tint: value === "00" ? Theme.textBright : Ink.mark
            }
            Readout {
                visible: menu.asked
                value: menu.count("waiting")
                caption: "waiting"
                size: 22
                tint: Theme.hot
                ink: Theme.hot
            }
            Item { Layout.fillWidth: true }
        }

        Repeater {
            model: menu.sessions

            MenuRow {
                id: row

                required property var modelData
                required property int index

                readonly property string status: modelData.state
                readonly property color ink: status === "error" || current ? Theme.hot : Ink.text

                page: menu
                entryIndex: index
                // Sessions that wait for an answer stand out, as in the bar.
                current: status === "waiting"
                clickable: !!modelData.window
                onClicked: Agents.focus(modelData)

                HudIcon {
                    visible: row.status === "working"
                    kind: "spinner"
                    size: 14
                    tint: Ink.mark
                    running: menu.active
                }
                Icon {
                    visible: row.status !== "working"
                    Layout.preferredWidth: 14
                    horizontalAlignment: Text.AlignHCenter
                    text: Agents.glyph(row.status)
                    color: row.ink
                    Pulse on opacity { running: row.current && menu.active }
                }

                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Tokens.spacing.extraSmall
                    text: row.modelData.name
                    font.bold: row.current
                    elide: Text.ElideRight
                    color: row.ink
                }

                // A session without a name already goes by its folder.
                Label {
                    readonly property string folder: menu.folder(row.modelData)
                    Layout.maximumWidth: 120
                    visible: folder !== row.modelData.name
                    text: folder
                    elide: Text.ElideMiddle
                    color: Ink.dim
                }

                Label {
                    text: row.status.toUpperCase()
                    font.pixelSize: 9
                    font.letterSpacing: 1
                    color: row.status === "working" ? Ink.mark : row.ink
                }
                Label {
                    Layout.preferredWidth: 52
                    Layout.rightMargin: Tokens.spacing.extraSmall
                    horizontalAlignment: Text.AlignRight
                    text: menu.age(row.modelData, clock.date.getTime())
                    font.bold: true
                    color: row.status === "error" || row.current ? Theme.hot : Theme.textBright
                }
            }
        }

        Label {
            Layout.fillWidth: true
            Layout.preferredHeight: Tokens.size.row
            verticalAlignment: Text.AlignVCenter
            visible: menu.sessions.length === 0
            leftPadding: Tokens.spacing.small
            color: Ink.dim
            text: "no sessions"
        }

        Item { Layout.fillHeight: true }
    }
}
