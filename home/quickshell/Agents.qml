// Pi sessions and what each is doing, as home/agents/pi/presence.ts publishes it.

pragma Singleton

import Quickshell
import Quickshell.I3
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    // Each session has pid, name, cwd, state (idle, working, waiting, done or
    // error), since (when that state began, in ms) and window (the pid of its
    // terminal window, if it has one).
    property var sessions: []

    Process {
        command: [Paths.agentSessions]
        running: true
        stdout: SplitParser {
            onRead: line => root.sessions = JSON.parse(line)
        }
    }

    // One beat for every working mark: they breathe together, and a list
    // update, which recreates the marks, does not restart them.
    property real beat: 1
    Pulse on beat {
        running: root.sessions.some(s => s.state === "working")
        period: 1800
        low: 0.35
    }

    function glyph(state) {
        if (state === "working") return String.fromCodePoint(0xf0765);  // md-circle
        if (state === "waiting") return String.fromCodePoint(0xf02d6);  // md-help
        if (state === "done")    return String.fromCodePoint(0xf012c);  // md-check
        if (state === "error")   return String.fromCodePoint(0xf0026);  // md-alert
        return String.fromCodePoint(0xf0766);                           // md-circle-outline
    }

    function focus(session) {
        I3.dispatch("[pid=" + session.window + "] focus");
    }

    // A prompt for a session goes to its inbox socket (home/agents/pi/inbox.ts).
    function say(session, text) {
        outbox.pending = JSON.stringify({ text: text }) + "\n";
        outbox.path = Quickshell.env("XDG_RUNTIME_DIR") + "/pi-inbox/" + session.pid + ".sock";
        outbox.connected = true;
    }

    Socket {
        id: outbox
        property string pending: ""
        onConnectedChanged: {
            if (!connected) return;
            write(pending);
            flush();
            connected = false;
        }
    }

    // The microphone: the first call records, the next one transcribes what
    // was said and sends it to the session the recording was started for
    // (home/agents/pi/pi-send.py).
    property bool listening: false
    function listen(session) {
        listening = !listening;
        I3.dispatch("exec pi-send --to " + session.pid + " --voice");
    }
}
