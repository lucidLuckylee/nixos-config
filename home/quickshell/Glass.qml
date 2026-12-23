// Whether the windows are translucent, read from the file the toggle script
// keeps (home/opaque.nix): empty while they are.

pragma Singleton

import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool on: true

    function toggle() {
        toggler.running = true;
    }

    Process {
        id: toggler
        command: [Paths.opaque, "toggle"]
    }

    FileView {
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
            + "/ghostty-opacity"
        watchChanges: true
        printErrors: false
        onLoaded: root.on = text().trim() === ""
        onFileChanged: reload()
    }
}
