// Bluetooth power, discovery and device actions.

import QtQuick
import QtQuick.Layouts

Item {
    id: menu

    // The menu page this is a part of.
    required property var page

    readonly property var adapter: Status.btAdapter
    readonly property bool live: Status.btLive

    readonly property int gap: Tokens.spacing.small
    readonly property int maxRows: 5
    readonly property int rows: live ? Math.max(1, devices.length) : 0

    readonly property int contentWidth: 300
    readonly property int contentHeight: listHeight(rows)

    function listHeight(n) {
        return Tokens.size.control + (n > 0 ? n * (Tokens.size.row + gap) : 0);
    }

    readonly property var devices: {
        if (!live || !adapter) return [];

        return [...adapter.devices.values].sort((a, b) =>
            (b.connected - a.connected)
            || (b.paired - a.paired)
            || Status.deviceName(a).localeCompare(Status.deviceName(b))
        ).slice(0, maxRows);
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: menu.gap

        RadioHeader {
            title: "Bluetooth"
            onGlyph: String.fromCodePoint(0xf00af)   // md-bluetooth
            offGlyph: String.fromCodePoint(0xf00b2)  // md-bluetooth-off
            live: menu.live
            available: menu.adapter !== null
            scanning: menu.adapter !== null && menu.adapter.discovering

            onPowerToggled: menu.adapter.enabled = !menu.adapter.enabled
            onScanToggled: menu.adapter.discovering = !menu.adapter.discovering
        }

        Loader {
            Layout.fillWidth: true
            Layout.fillHeight: true

            opacity: menu.live ? 1 : 0
            visible: opacity > 0
            active: menu.live || opacity > 0
            Behavior on opacity { Anim { motion: Motion.fastEffect } }

            sourceComponent: deviceList
        }

        // Keeps the header at the top while the list is hidden.
        Item { Layout.fillHeight: true }
    }

    Component {
        id: deviceList

        ColumnLayout {
            spacing: menu.gap

            ColumnLayout {
                Layout.fillWidth: true
                spacing: menu.gap

                Repeater {
                    model: menu.devices

                    DeviceRow {
                        required property var modelData
                        required property int index

                        page: menu.page
                        device: modelData
                        entryIndex: index
                    }
                }
            }

            Label {
                Layout.fillWidth: true
                Layout.preferredHeight: Tokens.size.row
                verticalAlignment: Text.AlignVCenter
                visible: menu.devices.length === 0
                leftPadding: Tokens.spacing.small
                color: Ink.dim
                text: menu.adapter && menu.adapter.discovering
                    ? "scanning…" : "no devices"
            }

            Item { Layout.fillHeight: true }
        }
    }
}
