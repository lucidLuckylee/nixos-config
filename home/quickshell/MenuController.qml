// One menu per screen, in one of two ways. With `hoverOpens`, resting on a
// pill opens its menu after a short dwell and leaving the bar and the menu
// closes it after a grace period; a click acts at once. Without, only a click
// opens a menu: that click sets the stage, on which resting on another pill
// switches menus, and the menu stays until its pill is clicked again or the
// bar is dismissed. A held pointer keeps the menu in place until its control
// has finished the gesture.

import QtQuick

QtObject {
    id: controller

    property bool hoverOpens: false
    onHoverOpensChanged: {
        staged = false;
        reconsider();
    }

    property string hoveredPill: ""
    property bool shapeHovered: false
    property bool pointerPressed: false

    property string openMenu: ""
    // Keep the outgoing page's geometry until the closing animation finishes.
    property string shown: ""
    // Set by the click that opens a menu where hover does not, and not by a
    // menu that opens by itself like a passphrase prompt.
    property bool staged: false
    // A click can dismiss a hovered pill without hover immediately reopening it.
    property string dismissedPill: ""

    readonly property int openDelay: 160
    readonly property int switchDelay: 110
    readonly property int closeDelay: 350

    // A menu that must stay up, like a passphrase prompt, overrides hover and
    // clicks. Once released, the stage gets back what it took over; elsewhere
    // it closes like any other menu, after the pointer leaves.
    property string pinned: ""
    property string underPin: ""
    onPinnedChanged: {
        if (pinned !== "") {
            if (openMenu !== pinned) underPin = openMenu;
            openMenu = pinned;
        } else {
            if (staged) openMenu = underPin;
            else if (hoverOpens) reconsider();
            else openMenu = "";
            underPin = "";
        }
    }

    readonly property bool keepOpen:
        staged || shapeHovered || hoveredPill !== "" || pointerPressed || pinned !== ""

    function hover(name, hovered) {
        if (hovered) {
            if (hoveredPill !== name) dismissedPill = "";
            hoveredPill = name;
        } else if (hoveredPill === name) {
            // An old pill's leave may arrive after the next pill's enter.
            hoveredPill = "";
            dismissedPill = "";
        }
    }

    function toggle(name) {
        if (name === "" || pinned !== "") return;
        opener.stop();
        if (openMenu === name) {
            dismissedPill = name;
            openMenu = "";
        } else {
            dismissedPill = "";
            if (!hoverOpens) staged = true;
            openMenu = name;
        }
    }

    // Opened from the keyboard, with no pointer on the bar to keep it open: it
    // stays, as after a click, until it is dismissed.
    function summon(name) {
        if (pinned !== "") return;
        opener.stop();
        if (openMenu === name) {
            openMenu = "";
        } else {
            staged = true;
            openMenu = name;
        }
    }

    function dismiss() {
        if (pinned !== "") return;
        opener.stop();
        openMenu = "";
    }

    onOpenMenuChanged: {
        if (openMenu !== "") shown = openMenu;
        else staged = false;
        reconsider();
    }
    onHoveredPillChanged: scheduleOpen()
    onPointerPressedChanged: scheduleOpen()
    onKeepOpenChanged: reconsider()

    // A function: a binding would still hold its old value in the handlers
    // of the properties it reads.
    function wanted() {
        return (hoverOpens || staged) && pinned === "" && !pointerPressed
            && hoveredPill !== "" && hoveredPill !== dismissedPill;
    }

    function scheduleOpen() {
        opener.stop();
        if (wanted() && hoveredPill !== openMenu) opener.start();
    }

    function reconsider() {
        if (openMenu === "" || keepOpen) closer.stop();
        // Start once per departure. Other state changes must not push the
        // deadline back indefinitely while the pointer is already outside.
        else if (!closer.running) closer.start();
    }

    readonly property Timer opener: Timer {
        interval: controller.openMenu !== ""
            ? controller.switchDelay : controller.openDelay
        onTriggered: if (controller.wanted()) controller.openMenu = controller.hoveredPill
    }

    readonly property Timer closer: Timer {
        interval: controller.closeDelay
        onTriggered: {
            if (!controller.keepOpen) controller.openMenu = "";
        }
    }
}
