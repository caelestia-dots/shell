pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Hyprland
import qs.services

// Sits inside Interactions (which would otherwise swallow clicks meant for the stage)
MouseArea {
    id: root

    required property Stage stage

    property HyprlandToplevel win: null
    property size winSize
    property point start
    property point grab
    property bool dragging

    acceptedButtons: Qt.LeftButton
    preventStealing: true

    onPressed: mouse => {
        const tile = stage.tileAt(mouse.x, mouse.y);
        win = tile?.modelData ?? null;
        winSize = tile ? Qt.size(tile.width, tile.height) : Qt.size(0, 0);
        start = mapToItem(null, mouse.x, mouse.y);
        const local = tile?.mapFromItem(stage, mouse.x, mouse.y);
        grab = tile ? Qt.point(local.x / tile.width, local.y / tile.height) : Qt.point(0.5, 0.5);
        dragging = false;
    }

    onPositionChanged: mouse => {
        if (!pressed || !win)
            return;
        const p = mapToItem(null, mouse.x, mouse.y);
        if (!dragging && Math.hypot(p.x - start.x, p.y - start.y) > drag.threshold) {
            dragging = true;
            MissionDrag.beginInternalDrag(win, stage.displayWs, "stage", stage.screen, p, winSize, grab);
        }
        if (dragging)
            MissionDrag.updateInternalDrag(stage.screen, p);
    }

    onReleased: mouse => {
        if (dragging) {
            dragging = false;
            MissionDrag.endInternalDrag(stage.screen, mapToItem(null, mouse.x, mouse.y));
        } else if (win) {
            MissionControlState.focusWindowAndClose(String(win.address), stage.screenState);
        } else {
            stage.screenState.missionControl = false;
        }
        win = null;
    }

    onCanceled: {
        dragging = false;
        win = null;
        MissionDrag.cancelInternalDrag();
    }

    // A HoverHandler does not steal hover from the drawers' own mouse area
    HoverHandler {
        id: hover

        cursorShape: root.stage.hoveredWin ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    Binding {
        target: root.stage
        property: "hoveredWin"
        value: hover.hovered && !root.dragging ? (root.stage.tileAt(hover.point.position.x, hover.point.position.y)?.modelData ?? null) : null
    }
}
