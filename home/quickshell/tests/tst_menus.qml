import QtQuick
import QtTest
import ".." as Shell

TestCase {
    id: test
    name: "BarMenus"
    width: 640
    height: 480
    when: windowShown
    visible: true

    property var scene
    Component {
        id: fixture
        Item {
            width: 640
            height: 480
            property alias menus: menus
            property alias surface: surface
            property alias slider: slider

            Shell.MenuController {
                id: menus
                shapeHovered: surface.hovered
                pointerPressed: surface.pressed
            }
            Shell.MenuSurface {
                id: surface
                width: 600
                height: 300
                Repeater {
                    model: ["volume", "clock"]
                    Item {
                        required property string modelData
                        required property int index
                        x: 380 + index * 110
                        width: 100
                        height: 28
                        HoverHandler {
                            onHoveredChanged: menus.hover(parent.modelData, hovered)
                        }
                        TapHandler { onTapped: menus.toggle(parent.modelData) }
                    }
                }
                MouseArea {
                    id: slider
                    x: 300; y: 100; width: 280; height: 30
                    property real value: 0
                    onPressed: event => value = event.x
                    onPositionChanged: event => { if (pressed) value = event.x; }
                }
            }
        }
    }

    function init() {
        scene = createTemporaryObject(fixture, test)
        verify(scene)
        verify(waitForRendering(scene))
        mouseMove(scene, 620, 450)
    }

    function openVolume() {
        mouseMove(scene, 430, 14)
        mouseClick(scene, 430, 14)
        compare(scene.menus.openMenu, "volume")
    }

    // Zoomed out: menus open on hover and close when the pointer has left.

    function hoverVolume() {
        scene.menus.hoverOpens = true
        mouseMove(scene, 430, 14)
        tryCompare(scene.menus, "openMenu", "volume")
        verify(!scene.menus.staged)
    }

    function test_hoverOpensAndLeavingCloses() {
        hoverVolume()
        mouseMove(scene, 400, 200)
        wait(scene.menus.closeDelay + 50)
        compare(scene.menus.openMenu, "volume", "The menu's own area keeps it open")
        mouseMove(scene, 620, 450)
        tryCompare(scene.menus, "openMenu", "")
        compare(scene.menus.shown, "volume", "Closing animation retains its page")
    }

    function test_briefHoverDoesNotOpen() {
        scene.menus.hoverOpens = true
        mouseMove(scene, 430, 14)
        wait(30)
        mouseMove(scene, 620, 450)
        wait(scene.menus.openDelay + 50)
        compare(scene.menus.openMenu, "")
    }

    function test_hoverClickDismissesUntilThePillIsLeft() {
        hoverVolume()
        mouseClick(scene, 430, 14)
        compare(scene.menus.openMenu, "")
        wait(scene.menus.openDelay + 50)
        compare(scene.menus.openMenu, "")
        mouseMove(scene, 250, 14)
        mouseMove(scene, 430, 14)
        tryCompare(scene.menus, "openMenu", "volume")
    }

    function test_leavingZoomedOutClosesAHoveredMenu() {
        hoverVolume()
        mouseMove(scene, 620, 450)
        scene.menus.hoverOpens = false
        tryCompare(scene.menus, "openMenu", "")
    }

    // The whole screen for the windows: only a click opens, and sets the stage.

    function test_hoverAloneDoesNotOpen() {
        mouseMove(scene, 430, 14)
        wait(scene.menus.switchDelay * 3)
        compare(scene.menus.openMenu, "")
        verify(!scene.menus.staged)
    }

    function test_clickSetsTheStageAndTakesItDown() {
        openVolume()
        verify(scene.menus.staged)
        mouseClick(scene, 430, 14)
        compare(scene.menus.openMenu, "")
        verify(!scene.menus.staged)
        compare(scene.menus.shown, "volume", "Closing animation retains its page")
    }

    function test_leavingTheBarKeepsTheMenu() {
        openVolume()
        mouseMove(scene, 620, 450)
        wait(500)
        compare(scene.menus.openMenu, "volume")
    }

    function test_dismissCloses() {
        openVolume()
        scene.menus.dismiss()
        compare(scene.menus.openMenu, "")
        verify(!scene.menus.staged)
    }

    function test_restingOnAnotherPillSwitches() {
        openVolume()
        mouseMove(scene, 540, 14)
        tryCompare(scene.menus, "openMenu", "clock")
        verify(scene.menus.staged)
    }

    function test_crossingAnotherPillDoesNotSwitch() {
        openVolume()
        mouseMove(scene, 540, 14)
        wait(30)
        mouseMove(scene, 400, 200)
        wait(scene.menus.switchDelay + 50)
        compare(scene.menus.openMenu, "volume")
    }

    function test_dragAcrossAPillDoesNotSwitch() {
        openVolume()
        mousePress(scene, 400, 115)
        verify(scene.surface.pressed)
        mouseMove(scene, 540, 14)
        wait(scene.menus.switchDelay + 50)
        compare(scene.menus.openMenu, "volume")
        verify(scene.slider.value > 0)
        mouseRelease(scene, 540, 14)
        mouseMove(scene, 541, 14)
        tryCompare(scene.menus, "openMenu", "clock")
    }

    function test_oldLeaveCannotCancelNewPill() {
        openVolume()
        scene.menus.hover("volume", true)
        scene.menus.hover("clock", true)
        scene.menus.hover("volume", false)
        tryCompare(scene.menus, "openMenu", "clock")
    }

    function test_summonedMenuStaysWithoutThePointer() {
        scene.menus.hoverOpens = true
        scene.menus.summon("clock")
        compare(scene.menus.openMenu, "clock")
        wait(scene.menus.closeDelay + 100)
        compare(scene.menus.openMenu, "clock")
        scene.menus.summon("clock")
        compare(scene.menus.openMenu, "")
        verify(!scene.menus.staged)
    }

    function test_pinnedMenuOpensWithoutTheStage() {
        scene.menus.pinned = "pinentry"
        compare(scene.menus.openMenu, "pinentry")
        verify(!scene.menus.staged)
        scene.menus.toggle("volume")
        scene.menus.dismiss()
        compare(scene.menus.openMenu, "pinentry")
        scene.menus.pinned = ""
        compare(scene.menus.openMenu, "")
    }

    function test_pinnedMenuGivesBackWhatItTookOver() {
        openVolume()
        scene.menus.pinned = "pinentry"
        compare(scene.menus.openMenu, "pinentry")
        scene.menus.pinned = ""
        compare(scene.menus.openMenu, "volume")
        verify(scene.menus.staged)
    }
}
