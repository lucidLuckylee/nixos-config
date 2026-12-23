// The machine at a glance: storage, memory, CPU load and temperature. They
// are read only while the menu is open.

import Quickshell.Io
import QtQuick
import QtQuick.Layouts

MenuPage {
    id: menu

    name: "system"

    readonly property int gap: Tokens.spacing.small
    readonly property int meterHeight: 32

    contentWidth: 320
    contentHeight: 4 * meterHeight + 3 * gap

    // The helper's last line: bytes, per cent and degrees (home/quickshell.nix).
    property var stats: null

    Process {
        command: [Paths.stats]
        running: menu.active
        stdout: SplitParser {
            onRead: line => menu.stats = JSON.parse(line)
        }
    }

    function size(bytes) {
        const gib = bytes / 1073741824;
        return (gib < 10 ? gib.toFixed(1) : Math.round(gib)) + " G";
    }

    // A reading with its level on a flat track.
    component Meter: Item {
        id: meter

        property string title
        property string value
        property real fraction: 0
        property bool alarm: false

        Layout.fillWidth: true
        Layout.preferredHeight: menu.meterHeight

        Label {
            anchors.left: parent.left
            anchors.leftMargin: Tokens.spacing.small
            text: meter.title
        }
        Label {
            anchors.right: parent.right
            anchors.rightMargin: Tokens.spacing.small
            text: meter.value
            color: meter.alarm ? Theme.hot : Ink.dim
        }

        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Tokens.spacing.small
            anchors.rightMargin: Tokens.spacing.small
            anchors.bottomMargin: 4
            height: 6
            color: Qt.alpha(Ink.text, 0.2)

            Rectangle {
                height: parent.height
                width: Math.round(parent.width * Math.max(0, Math.min(1, meter.fraction)))
                color: meter.alarm ? Theme.hot : Ink.mark

                Behavior on width { Anim { motion: Motion.effect } }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: menu.gap

        Meter {
            title: "Storage"
            value: menu.stats
                ? menu.size(menu.stats.diskFree) + " free of " + menu.size(menu.stats.diskTotal) : "…"
            fraction: menu.stats ? menu.stats.diskUsed / menu.stats.diskTotal : 0
            alarm: fraction > 0.92
        }
        Meter {
            title: "Memory"
            value: menu.stats
                ? menu.size(menu.stats.memUsed) + " of " + menu.size(menu.stats.memTotal) : "…"
            fraction: menu.stats ? menu.stats.memUsed / menu.stats.memTotal : 0
            alarm: fraction > 0.92
        }
        Meter {
            title: "CPU"
            value: menu.stats ? menu.stats.cpu + " %" : "…"
            fraction: menu.stats ? menu.stats.cpu / 100 : 0
        }
        Meter {
            title: "Temperature"
            value: !menu.stats ? "…" : menu.stats.temp < 0 ? "n/a" : menu.stats.temp + " °C"
            fraction: menu.stats ? menu.stats.temp / 100 : 0
            alarm: menu.stats !== null && menu.stats.temp >= 85
        }
    }
}
