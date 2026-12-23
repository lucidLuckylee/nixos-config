// Which of the bar's two modes is on. Zoomed out, the windows stand back
// inside the frame with gaps and rounded corners, and menus open on hover.
// Otherwise they have the whole screen below a plain bar, and a click on a
// pill sets the stage for as long as its menu is open.

pragma Singleton

import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool zoomedOut: false

    function toggle() {
        zoomedOut = !zoomedOut;
        file.setText(zoomedOut ? "zoomed-out\n" : "max\n");
    }

    // Kept outside Quickshell's per-shell state, whose path changes with every rebuild.
    FileView {
        id: file
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
            + "/quickshell-bar-mode"
        printErrors: false
        onLoaded: root.zoomedOut = text().trim() === "zoomed-out"
    }
}
