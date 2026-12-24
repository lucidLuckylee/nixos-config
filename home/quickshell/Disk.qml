// What fills the disk, as the background scan last measured it
// (home/disk-usage.py). The bar only reads the stored numbers.

pragma Singleton

import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: root

    // Biggest first; each has name, bytes, path and its biggest `children`.
    property var entries: []
    property real total: 0
    property real used: 0
    property real free: 0
    property date scanned: new Date(0)
    readonly property bool known: entries.length > 0

    function load() {
        const raw = file.text().trim();
        if (raw === "") return;
        const data = JSON.parse(raw);
        entries = data.entries;
        total = data.total;
        used = data.used;
        free = data.free;
        scanned = new Date(data.scanned * 1000);
    }

    FileView {
        id: file
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache")
            + "/quickshell/disk.json"
        watchChanges: true
        printErrors: false
        onLoaded: root.load()
        onFileChanged: reload()
    }
}
