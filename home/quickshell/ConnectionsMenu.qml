// Wi-Fi and Bluetooth side by side: each with its radio's switch and what it
// can connect to.

import QtQuick
import QtQuick.Layouts

MenuPage {
    id: menu

    name: "connections"

    contentWidth: wifi.contentWidth + Tokens.spacing.large + bluetooth.contentWidth
    contentHeight: Math.max(wifi.contentHeight, bluetooth.contentHeight)
    typing: wifi.typing

    RowLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.large

        WifiSection {
            id: wifi
            page: menu
            Layout.preferredWidth: contentWidth
            Layout.fillHeight: true
        }

        BluetoothSection {
            id: bluetooth
            page: menu
            Layout.preferredWidth: contentWidth
            Layout.fillHeight: true
        }
    }
}
