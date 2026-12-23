// What keeps the windows clear of the bar's strip and, on the stage, of the
// frame: one unseen surface per screen edge that reserves the room. The bar
// covers the whole screen and cannot reserve any itself.

import Quickshell
import Quickshell.Wayland
import QtQuick

Scope {
    id: reserve

    property var modelData
    property int top: 0
    property int side: 0

    Edge {
        anchors.top: true
        anchors.left: true
        anchors.right: true
        exclusiveZone: reserve.top
    }
    Edge {
        anchors.left: true
        anchors.top: true
        anchors.bottom: true
        exclusiveZone: reserve.side
    }
    Edge {
        anchors.right: true
        anchors.top: true
        anchors.bottom: true
        exclusiveZone: reserve.side
    }
    Edge {
        anchors.bottom: true
        anchors.left: true
        anchors.right: true
        exclusiveZone: reserve.side
    }

    component Edge: PanelWindow {
        screen: reserve.modelData
        implicitWidth: 1
        implicitHeight: 1
        color: "transparent"
        exclusionMode: ExclusionMode.Normal
        mask: Region {}
        WlrLayershell.namespace: "holo-edge"
    }
}
