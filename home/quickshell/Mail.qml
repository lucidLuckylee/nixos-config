// The newest inbox messages from the mail cache, refreshed by the helper script.

pragma Singleton

import Quickshell
import Quickshell.I3
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    readonly property string cache:
        (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache")
        + "/quickshell/mail.json"

    // Rows carry `date` as Date, `body`, `link` and `host` where a mail asks
    // for a click, and `invite` where it brings a calendar invitation.
    property var messages: []
    property int unseen: 0
    property date synced: new Date(0)
    readonly property bool syncing: sync.running
    property bool failed: false

    readonly property int refreshMinutes: 5

    function refresh() {
        if (!sync.running) sync.running = true;
    }

    // A confirmation mail is waited for: an opened menu looks again soon.
    function refreshIfStale() {
        if (Date.now() - synced.getTime() > 30000) refresh();
    }

    function open(url) {
        if (url) Quickshell.execDetached(["xdg-open", url]);
    }

    // Mod+m: the menu on the focused screen (home/quickshell.nix).
    signal summoned(string screen)
    IpcHandler {
        target: "mail"
        function toggle(): void {
            root.summoned(I3.focusedMonitor ? I3.focusedMonitor.name : Quickshell.screens[0].name);
        }
    }

    // What became of an invitation put into the calendar, by its mail's uid:
    // "busy", "done" or "failed".
    property var applied: ({})
    function mark(uid, state) {
        applied = Object.assign({}, applied, { [uid]: state });
    }

    // Adds the event to the calendar, replaces it, or removes a cancelled one.
    function apply(message) {
        if (applier.running || !message.invite) return;
        applier.uid = message.uid;
        applier.command = [Paths.mail, "--apply", message.invite.file];
        mark(message.uid, "busy");
        applier.running = true;
    }

    Process {
        id: applier
        property int uid
        onExited: exitCode => {
            root.mark(uid, exitCode === 0 ? "done" : "failed");
            if (exitCode === 0) Agenda.refresh();
        }
    }

    function load() {
        const raw = file.text().trim();
        if (raw === "") return;
        const data = JSON.parse(raw);
        messages = data.messages.map(m => Object.assign({}, m, { date: new Date(m.date) }));
        unseen = data.unseen;
        synced = new Date(data.synced);
    }

    Process {
        id: sync
        command: [Paths.mail, root.cache]
        running: true
        onExited: exitCode => root.failed = exitCode !== 0
    }

    Timer {
        interval: root.refreshMinutes * 60000
        repeat: true
        running: true
        onTriggered: root.refresh()
    }

    FileView {
        id: file
        path: root.cache
        watchChanges: true
        printErrors: false
        onLoaded: root.load()
        onFileChanged: reload()
    }
}
