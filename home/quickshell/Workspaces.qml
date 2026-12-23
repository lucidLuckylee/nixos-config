// Workspaces for one monitor: the focused one in the accent, an urgent one in the alarm colour.

import QtQuick
import Quickshell.I3

Item {
    id: root

    required property string monitor

    implicitWidth: chips.x + chips.width

    // Numbered workspaces come first, followed by the configured named order.
    function rank(ws) {
        if (ws.num > 0) return ws.num;

        const known = Session.namedWorkspaces.indexOf(ws.name);
        return known >= 0 ? 1000 + known : 2000;
    }

    readonly property var shown: I3.workspaces.values
        .filter(ws => ws.monitor && ws.monitor.name === root.monitor)
        .sort((a, b) => root.rank(a) - root.rank(b))

    Row {
        id: chips
        // Clear of the screen's corner; the pills keep as much on the other side.
        x: Tokens.spacing.medium
        height: parent.height
        spacing: 4

        Repeater {
            model: root.shown

            Item {
                id: chip
                required property var modelData

                readonly property bool urgent: modelData.urgent && !modelData.focused

                // Whole pixels keep the later chips sharp.
                width: Math.max(24, Math.ceil(text.implicitWidth) + 14)
                height: parent.height

                Icon {
                    id: text
                    anchors.centerIn: parent
                    text: chip.modelData.name
                    color: chip.modelData.focused ? Theme.primary
                        : (chip.urgent ? Theme.hot : Theme.warm)
                    opacity: chip.modelData.focused || chip.modelData.active || chip.urgent ? 1 : 0.75

                    Behavior on color { CAnim { motion: Motion.fastEffect } }
                }

                TapHandler {
                    onTapped: I3.dispatch("workspace " + chip.modelData.name)
                }
            }
        }
    }
}
