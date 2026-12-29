pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.services

// Invisible grab handles over the live Hyprland windows in the stage area.
// Dragging a handle spawns a MissionDrag clone to drop onto a workspace card;
// hovering focuses the real Hyprland window underneath so it stays natively focusable;
// holding Super disables this layer so Hyprland's native Super+drag retiles directly.
MouseArea {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property string activeWs: monitor?.activeWorkspace?.address ?? ""
    readonly property HyprlandToplevel hoveredWin: hover.hovered && !dragging ? toplevelAt(hover.point.position.x, hover.point.position.y) : null

    property HyprlandToplevel win: null
    property size winSize
    property point start
    property point grab
    property bool dragging

    function toplevelAt(px: real, py: real): HyprlandToplevel {
        const gx = root.screen.x + root.x + px;
        const gy = root.screen.y + root.y + py;
        const ignoredTags = GlobalConfig.bar.workspaces.ignoredTags;
        const list = Hypr.toplevels.values;
        let best = null;
        let bestFloating = false;
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            if (!t || (t.workspace?.address ?? "") !== root.activeWs)
                continue;
            if (Hypr.isToplevelIgnored(t, ignoredTags))
                continue;
            const ipc = t.lastIpcObject;
            if (!ipc?.at || !ipc?.size)
                continue;
            const wx = ipc.at[0];
            const wy = ipc.at[1];
            const ww = ipc.size[0];
            const wh = ipc.size[1];
            if (gx >= wx && gx <= wx + ww && gy >= wy && gy <= wy + wh) {
                const fl = !!ipc.floating;
                if (!best || fl || !bestFloating) {
                    best = t;
                    bestFloating = fl;
                }
            }
        }
        return best;
    }

    acceptedButtons: Qt.LeftButton
    preventStealing: true

    // Keep Hyprland's real window focus following hover just like outside MC
    onHoveredWinChanged: {
        if (!root.screenState.missionControl || dragging || MissionDrag.dragActive || !hoveredWin?.address)
            return;
        const clean = String(hoveredWin.address).replace(/^0x/, "");
        if (clean)
            Hypr.dispatch(`hl.dsp.focus({ window = "address:0x${clean}" })`);
    }

    Component.onCompleted: {
        MissionDrag.registerHitTester("stage", screen.name, (gx, gy) => {
            if (!root.screenState.missionControl)
                return "";
            const local = root.mapFromItem(null, gx - root.screen.x, gy - root.screen.y);
            return root.contains(local) ? root.activeWs : "";
        });
    }

    Component.onDestruction: MissionDrag.unregisterHitTester("stage", screen.name)

    onPressed: mouse => {
        const t = toplevelAt(mouse.x, mouse.y);
        win = t;
        const ipc = t?.lastIpcObject;
        if (ipc?.at && ipc?.size) {
            winSize = Qt.size(ipc.size[0], ipc.size[1]);
            const gx = root.screen.x + root.x + mouse.x;
            const gy = root.screen.y + root.y + mouse.y;
            grab = Qt.point(
                Math.max(0, Math.min(1, (gx - ipc.at[0]) / Math.max(1, ipc.size[0]))),
                Math.max(0, Math.min(1, (gy - ipc.at[1]) / Math.max(1, ipc.size[1])))
            );
        } else {
            winSize = Qt.size(0, 0);
            grab = Qt.point(0.5, 0.5);
        }
        start = mapToItem(null, mouse.x, mouse.y);
        dragging = false;
    }

    onPositionChanged: mouse => {
        if (!pressed || !win)
            return;
        const p = mapToItem(null, mouse.x, mouse.y);
        if (!dragging && Math.hypot(p.x - start.x, p.y - start.y) > drag.threshold) {
            dragging = true;
            MissionDrag.beginInternalDrag(win, activeWs, "stage", screen, p, winSize, grab);
        }
        if (dragging)
            MissionDrag.updateInternalDrag(screen, p);
    }

    onReleased: mouse => {
        if (dragging || (MissionDrag.dragActive && MissionDrag.dragSource !== "external")) {
            // Drop is committed by Hyprland's mc-lmb-up bind (survives releaseAllMouseButtons)
            dragging = false;
        } else if (win) {
            MissionControlState.focusWindowAndClose(String(win.address), screenState);
        } else {
            screenState.missionControl = false;
        }
        win = null;
    }

    onCanceled: {
        dragging = false;
        win = null;
    }

    HoverHandler {
        id: hover

        cursorShape: (!root.dragging && root.hoveredWin) ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
}
