// Draw the pane as one fluid shape: the bar's strip, the frame that grows
// round the screen on the stage and the drawer of an open menu. Track the pill
// the drawer hangs from, and light it.

import QtQuick

Item {
    id: chrome

    property int barHeight: 28

    // How far the stage is set: 0 is the plain bar, 1 the frame all round.
    property real stage: 0
    // The frame's thickness on the stage and the rounding of what it leaves open.
    readonly property int edge: Tokens.spacing.medium
    readonly property int ring: Tokens.rounding.largeIncreased
    // On the stage the windows stand this far apart and from the frame.
    // SwayFX rounds their corners while they have gaps (see home/linux.nix),
    // about the same centre as the frame's: by `ring - gap`.
    readonly property int gap: Tokens.spacing.small

    property bool open: false
    property string current: ""

    property Item pills
    property Item tracked
    readonly property real trackedX: tracked ? pills.x + tracked.x : 0
    readonly property real trackedWidth: tracked ? tracked.width : 0
    property real slideX: 0
    property real slideWidth: 0
    readonly property real pillX: trackedX + slideX
    readonly property real pillWidth: trackedWidth + slideWidth
    readonly property real pillGap: width - pillX - pillWidth

    function findPill(name) {
        if (!pills) return null;
        for (let i = 0; i < pills.children.length; i++)
            if (pills.children[i].menu === name) return pills.children[i];
        return null;
    }

    // The pill a menu hangs from is lit in the accent until the drawer is back
    // in the bar.
    Binding {
        target: chrome.tracked
        property: "highlighted"
        value: chrome.reveal > 0.01
        when: chrome.tracked !== null
        restoreMode: Binding.RestoreBindingOrValue
    }

    onCurrentChanged: retarget()
    onOpenChanged: retarget()

    function retarget() {
        // Leave a closing menu where it was.
        if (!open) return;
        const next = findPill(current);
        if (next === tracked) return;
        const fromX = pillX, fromWidth = pillWidth;
        tracked = next;
        slide.stop();
        if (reveal > 0.01 && next && fromWidth > 0) {
            slideX = fromX - trackedX;
            slideWidth = fromWidth - trackedWidth;
            slide.start();
        } else {
            slideX = 0;
            slideWidth = 0;
        }
    }

    ParallelAnimation {
        id: slide
        Anim { target: chrome; property: "slideX"; to: 0; motion: Motion.spatial }
        Anim { target: chrome; property: "slideWidth"; to: 0; motion: Motion.spatial }
    }

    // MenuPage children live inside the clipped content host.
    default property alias content: hostContent.data

    // The drawer's own margin round what it holds, and the padding inside that.
    readonly property int frame: Tokens.spacing.extraSmall
    readonly property int pad: Tokens.padding.medium
    // The drawer's corners, the frame's and, less their gap, the windows' are one family.
    readonly property int corner: ring
    // How far apart the drawer and the bar start to flow into each other.
    readonly property int melt: 20

    readonly property int tongueInset: corner + frame

    readonly property Item currentPage: {
        const pages = hostContent.children;
        for (let i = 0; i < pages.length; i++)
            if (pages[i].name === current) return pages[i];
        return null;
    }
    readonly property string typingMenu: currentPage && currentPage.typing ? currentPage.name : ""
    readonly property int contentWidth: currentPage ? currentPage.contentWidth : 0
    readonly property int contentHeight: currentPage ? currentPage.contentHeight : 0

    // Each motion below follows its Behavior's own target. A binding on what
    // triggers the Behavior would update only after the animation has started
    // and give every change the motion meant for the previous one.
    property real reveal: open ? 1 : 0
    Behavior on reveal {
        id: revealing
        Anim { motion: revealing.targetValue > 0 ? Motion.fastSpatial : Motion.standard }
    }

    // Clamp only the floor so the opening overshoot remains visible.
    readonly property real grow: Math.max(0, reveal)

    property real smoothContentWidth: contentWidth
    property real smoothContentHeight: contentHeight

    // Shrink without overshoot to avoid squeezing below the new content size.
    Behavior on smoothContentWidth {
        id: widening
        enabled: chrome.reveal > 0.01
        Anim {
            motion: widening.targetValue < chrome.smoothContentWidth
                ? Motion.standard : Motion.fastSpatial
        }
    }
    Behavior on smoothContentHeight {
        id: lengthening
        enabled: chrome.reveal > 0.01
        Anim {
            motion: lengthening.targetValue < chrome.smoothContentHeight
                ? Motion.standard : Motion.fastSpatial
        }
    }

    readonly property real hostWidth: Math.max(smoothContentWidth + pad * 2,
                                               pillWidth)
    readonly property real hostHeight: smoothContentHeight + pad * 2

    readonly property real boxWidth: hostWidth + frame * 2

    // How far the drawer's floor hangs below the bar. It starts inside the
    // bar, where the two do not flow together yet, so the drawer swells out
    // of the bar's edge instead of sliding from behind it.
    readonly property real drop: (hostHeight + frame * 2 + melt) * grow - melt
    readonly property real boxHeight: Math.max(0, drop)

    readonly property real hostTop: barHeight + frame
    readonly property real hostVisibleHeight: Math.max(0, drop - frame * 2)

    // Let the drawer's inset collapse when its pill or the screen edge leaves no room.
    readonly property real liveInset:
        Math.max(0, Math.min(tongueInset,
                             Math.min(hostWidth - pillWidth, pillGap - frame)))
    readonly property real tongueX: hostWidth - liveInset - pillWidth

    readonly property real rightOffset:
        Math.max(0, pillGap - liveInset - frame)
    readonly property real boxX: width - rightOffset - boxWidth

    readonly property real hostLeft: boxX + frame
    readonly property real hostRight: boxX + boxWidth - frame

    // Share corner geometry with the window input mask.
    readonly property real boxRadius: Math.min(corner, boxHeight)

    ShaderEffect {
        anchors.fill: parent

        // The frame stands off the screen until the stage is set, further
        // than a drawer at the screen's edge would flow towards it.
        readonly property real away: chrome.melt * 2
        readonly property real inset: (chrome.edge + away) * chrome.stage - away

        readonly property vector2d size: Qt.vector2d(width, height)
        readonly property real stage: chrome.stage
        readonly property vector4d hole: Qt.vector4d(
            inset, chrome.barHeight, width - inset * 2, height - chrome.barHeight - inset)
        readonly property real holeRadius: chrome.ring * Math.max(0, chrome.stage)
        // From above the screen, so that only its floor and sides shape the pane.
        readonly property vector4d drawer: Qt.vector4d(
            chrome.boxX, -chrome.melt, chrome.boxWidth, chrome.barHeight + chrome.drop + chrome.melt)
        readonly property real drawerRadius: chrome.corner
        readonly property real smoothing: chrome.melt

        // A lit turquoise pane, a whiter line along its edge and a primary glow beyond.
        readonly property color fill: Qt.tint(Theme.panel, Qt.alpha(Theme.primary, 0.2))
        readonly property color line: Theme.rim
        readonly property color glow: Theme.primary
        readonly property real glowStrength: 0.15
        readonly property color scan: Theme.primary
        readonly property real scanStrength: 0.10
        // As translucent as the windows, and solid with them (Glass.qml).
        property real paneOpacity: Glass.on ? Theme.windowOpacity : 1
        Behavior on paneOpacity { Anim { motion: Motion.effect } }

        fragmentShader: Qt.resolvedUrl("pane.frag.qsb")
    }

    Item {
        // Reveal full-size contents by clipping, without relaying them out every frame.
        id: hostClip

        x: chrome.hostLeft + chrome.pad
        y: chrome.hostTop + chrome.pad
        width: Math.max(0, chrome.hostWidth - chrome.pad * 2)
        height: Math.max(0, chrome.hostVisibleHeight - chrome.pad * 2)
        clip: true

        opacity: Math.min(1, chrome.reveal)
        visible: opacity > 0 && height > 0

        Item {
            id: hostContent
            width: hostClip.width
            height: Math.max(0, chrome.hostHeight - chrome.pad * 2)
        }
    }
}
