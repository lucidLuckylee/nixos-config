// One menu controller and bar per screen.

import Quickshell
import QtQuick

ShellRoot {
    Variants {
        model: Quickshell.screens

        Scope {
            id: shell
            property var modelData

            MenuController {
                id: menus
                hoverOpens: Mode.zoomedOut
                shapeHovered: bar.shapeHovered
                pointerPressed: bar.pointerPressed
                pinned: Pinentry.pending && Pinentry.screen === shell.modelData.name
                    ? "pinentry" : bar.typingMenu
            }

            Connections {
                target: Mail
                function onSummoned(screen) {
                    if (screen === shell.modelData.name) menus.summon("mail");
                }
            }

            EdgeGlow { modelData: shell.modelData }
            Reserve {
                modelData: shell.modelData
                top: bar.barHeight
                side: bar.edges
            }
            LauncherDismiss {
                modelData: shell.modelData
                hole: bar.launcherRect
            }

            Bar {
                id: bar
                modelData: shell.modelData

                openMenu: menus.openMenu
                shown: menus.shown
                staged: menus.staged
                onDismissed: menus.dismiss()
                onPillHover: (name, hovered) => menus.hover(name, hovered)
                onPillActivated: name => menus.toggle(name)
            }
        }
    }
}
