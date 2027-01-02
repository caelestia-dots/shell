pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

Singleton {
    id: root

    // Shared window drag state ("", "external", "strip", "stage")
    property bool dragActive: false
    property string dragSource: ""
    property string draggedAddress: ""
    property HyprlandToplevel draggedToplevel: null
    property string dragOriginWs: ""
    property size dragInitialSize: Qt.size(0, 0)
    property point grabPoint: Qt.point(0.5, 0.5) // where the cursor holds the dragged window, as fractions of its size
    property bool cloneMorphed: false
    property point cursorPos: Qt.point(0, 0)
    property string hoverWs: ""
    // Set at the drop moment on "new" (after _resetDrag, inside moveWindow):
    // the strip's ghost card reads this to vanish dead-on instead of fading
    // right while Hyprland creates the workspace. Cleared at next drag begin.
    property bool droppedOnNew: false

    // Hover-hold workspace preview state while dragging a window
    property string stagePreviewWs: ""
    property string _pendingStageWs: ""
    property string _previewReturnWs: ""
    property bool _grabLost: false
    property bool stageDropHovered: false

    // Pill hover dwell state for external SUPER + drag
    property ScreenState pendingPillState: null

    // Real Hyprland window currently dimmed to 40% opacity during a drag
    property string _dimmedAddress: ""

    // Registered card and stage hit-testers per screen name: fn(globalX, globalY) -> wsId string
    property var _hitTesters: ({
            card: {},
            stage: {}
        })

    function _setDimmed(address: string, opacity: real): void {
        const clean = String(address ?? "").replace(/^0x/, "");
        if (!clean) {
            if (_dimmedAddress) {
                Hypr.dispatch(`hl.dsp.window.set_prop({ window = "address:0x${_dimmedAddress}", prop = "opacity", value = "1.0 1.0" })`);
                _dimmedAddress = "";
            }
            return;
        }
        if (_dimmedAddress && _dimmedAddress !== clean)
            Hypr.dispatch(`hl.dsp.window.set_prop({ window = "address:0x${_dimmedAddress}", prop = "opacity", value = "1.0 1.0" })`);
        const val = opacity.toFixed(2);
        Hypr.dispatch(`hl.dsp.window.set_prop({ window = "address:0x${clean}", prop = "opacity", value = "${val} ${val}" })`);
        _dimmedAddress = clean;
    }

    // kind is "card" or "stage"
    function registerHitTester(kind: string, screenName: string, fn: var): void {
        if (screenName)
            _hitTesters[kind][screenName] = fn;
    }

    function unregisterHitTester(kind: string, screenName: string): void {
        delete _hitTesters[kind][screenName];
    }

    function hitTest(kind: string, gx: real, gy: real): string {
        for (const fn of Object.values(_hitTesters[kind])) {
            const ws = fn(gx, gy);
            if (ws)
                return ws;
        }
        return "";
    }

    function resolveDropTarget(gx: real, gy: real): string {
        return hitTest("card", gx, gy) || hitTest("stage", gx, gy);
    }

    // Wraps existing Hypr.moveWindowToWorkspace + delayed follow-focus logic.
    function moveWindow(address: string, wsId: string, follow: bool, originWs: string): void {
        const cleanAddr = String(address ?? "").replace(/^0x/, "");
        // "new" is the strip's offer; Hyprland creates the workspace when the window arrives
        const targetWs = wsId === "new" ? String(WorkspaceGroups.nextFreeId()) : String(wsId ?? "");
        if (!cleanAddr || !targetWs)
            return;

        const ws = Hypr.workspaceByAddress(targetWs);
        const group = WorkspaceGroups.workspaceGroupFor(targetWs);
        const targetMon = group?.monitor ?? ws?.monitor ?? null;
        const targetMonName = String(targetMon?.name ?? "");
        if (targetMon && !WorkspaceGroups.monitorOnline(targetMon)) {
            Toaster.toast(Tr.tr("Move blocked"), Tr.tr("%1 is offline — replug or reboot").arg(group?.label ?? targetMonName), "link_off", Toast.Warning);
            return;
        }

        const prevMonName = String(Hypr.focusedMonitor?.name ?? "");
        const originMonName = WorkspaceGroups.workspaceMonitorName(originWs || dragOriginWs) || prevMonName;

        if (wsId === "new")
            droppedOnNew = true;
        Hypr.moveWindowToWorkspace(cleanAddr, targetWs, false);
        if (follow) {
            followTimer.address = cleanAddr;
            followTimer.restart();
        }

        if (targetMonName && originMonName && originMonName !== targetMonName) {
            const movedGroup = group ?? WorkspaceGroups.workspaceGroupFor(targetWs);
            const monLabel = movedGroup ? Tr.tr("Monitor %1").arg(movedGroup.index + 1) : targetMonName;
            const shortName = movedGroup?.shortName ?? targetMonName;
            Toaster.toast(Tr.tr("Moved to %1 · ws %2").arg(monLabel).arg(WorkspaceGroups.labelFor(targetWs)), Tr.tr("Window moved to %1").arg(shortName), "swap_horiz", Toast.Info);
        }
    }

    // Pill hover dwell (external SUPER + drag)
    function updatePillHover(screen: ShellScreen, screenState: ScreenState, inside: bool): void {
        const eligible = GlobalConfig.missionControl.enabled && GlobalConfig.missionControl.onDrag && WindowDrag.active && WindowDrag.address !== "" && !cloneMorphed;

        if (!inside || !eligible) {
            pillDwellTimer.stop();
            return;
        }

        pendingPillState = screenState;
        if (!pillDwellTimer.running)
            pillDwellTimer.start();
    }

    function _activateExternalClone(state: ScreenState, markOpened: bool): void {
        const addr = WindowDrag.address;
        if (!addr)
            return;
        const tl = Hypr.toplevels.values.find(t => String(t.address).replace(/^0x/, "") === addr) ?? null;
        if (state)
            MissionControlState.pinnedState = state;
        root.dragSource = "external";
        root.droppedOnNew = false;
        root.draggedAddress = addr;
        root.draggedToplevel = tl;
        root.dragOriginWs = String(WindowDrag.originWs ?? "");
        root.dragInitialSize = Qt.size(Math.max(1, WindowDrag.winWidth || tl?.lastIpcObject?.size?.[0] || 0), Math.max(1, WindowDrag.winHeight || tl?.lastIpcObject?.size?.[1] || 0));
        root.dragActive = true;
        root.cloneMorphed = true;
        root._setDimmed(addr, 0.0);
        if (markOpened && state) {
            // Kick a tiled window back into the stage so it sits still at 40% opacity while the clone is held
            if (!WindowDrag.wasFloating)
                Hypr.dispatch(`hl.dsp.window.float({ window = "address:0x${addr}", action = "disable" })`);
            WindowDrag.openedState = state;
            state.missionControl = true;
        }
    }

    function _updateDropHover(gx: real, gy: real): void {
        const card = hitTest("card", gx, gy);
        hoverWs = card;
        const stageWs = card === "" ? hitTest("stage", gx, gy) : "";
        stageDropHovered = stageWs !== "" && stageWs !== dragOriginWs;
    }

    function _activeMonitorName(): string {
        return String(Hypr.monitorFor(MissionControlState.activeScreen)?.name ?? MissionControlState.activeScreen?.name ?? "");
    }

    function _hoverBelongsToActiveMonitor(wsId: string): bool {
        if (!wsId)
            return false;
        const g = WorkspaceGroups.workspaceGroupFor(wsId);
        return !!(g && g.name === _activeMonitorName());
    }

    function updateExternalCursor(gx: real, gy: real): void {
        if (!root.cloneMorphed && MissionControlState.isOpen && WindowDrag.active && WindowDrag.address !== "" && MissionControlState.activeScreen) {
            const home = String(WindowDrag.originWs ?? "");
            const onHomeStage = home !== "" && root.hitTest("stage", gx, gy) === home;
            if (!onHomeStage)
                root._activateExternalClone(MissionControlState.activeState, false);
        }
        cursorPos = Qt.point(gx, gy);
        if (cloneMorphed && MissionControlState.activeScreen)
            _updateDropHover(gx, gy);
    }

    // Internal drag (from strip card thumbnail or fullscreen stage clone)
    function beginInternalDrag(toplevel: HyprlandToplevel, originWs: string, source: string, screen: ShellScreen, winPos: point, winSize: size, grab: point): void {
        if (!toplevel)
            return;
        grabPoint = grab;
        droppedOnNew = false;
        _grabLost = false;
        dragSource = source;
        draggedToplevel = toplevel;
        draggedAddress = String(toplevel.address).replace(/^0x/, "");
        dragOriginWs = originWs;
        dragInitialSize = winSize;
        cursorPos = Qt.point(screen.x + winPos.x, screen.y + winPos.y);
        dragActive = true;
        if (source === "stage")
            _setDimmed(draggedAddress, 0.4);
        _updateDropHover(cursorPos.x, cursorPos.y);
    }

    function updateInternalDrag(screen: ShellScreen, winPos: point): void {
        if (!dragActive || dragSource === "external")
            return;
        cursorPos = Qt.point(screen.x + winPos.x, screen.y + winPos.y);
        _updateDropHover(cursorPos.x, cursorPos.y);
    }

    function endInternalDrag(screen: ShellScreen, winPos: point): string {
        if (!dragActive || dragSource === "external")
            return "";
        const gx = (screen?.x ?? 0) + winPos.x;
        const gy = (screen?.y ?? 0) + winPos.y;
        const targetWs = resolveDropTarget(gx, gy);
        const addr = draggedAddress;
        const origin = dragOriginWs;
        if (targetWs && targetWs !== origin)
            _previewReturnWs = ""; // keep the previewed workspace on successful drop
        cancelInternalDrag();
        if (targetWs && targetWs !== origin) {
            moveWindow(addr, targetWs, GlobalConfig.missionControl.followWindow, origin);
            return targetWs;
        }
        return "";
    }

    function commitDrop(): string {
        if (!dragActive || dragSource === "external")
            return "";
        const targetWs = resolveDropTarget(cursorPos.x, cursorPos.y);
        const addr = draggedAddress;
        const origin = dragOriginWs;
        if (targetWs && targetWs !== origin)
            _previewReturnWs = ""; // keep the previewed workspace on successful drop
        cancelInternalDrag();
        if (targetWs && targetWs !== origin) {
            moveWindow(addr, targetWs, GlobalConfig.missionControl.followWindow, origin);
            return targetWs;
        }
        return "";
    }

    function _resetDrag(): void {
        _setDimmed("", 1.0);
        const returnWs = _previewReturnWs;
        _previewReturnWs = "";
        _grabLost = false;
        grabPoint = Qt.point(0.5, 0.5);
        stagePreviewTimer.stop();
        _pendingStageWs = "";
        stagePreviewWs = "";
        cloneMorphed = false;
        dragActive = false;
        dragSource = "";
        draggedAddress = "";
        draggedToplevel = null;
        dragOriginWs = "";
        dragInitialSize = Qt.size(0, 0);
        hoverWs = "";
        stageDropHovered = false;
        if (returnWs)
            WorkspaceGroups.activateWorkspace(returnWs, Hypr.monitorFor(MissionControlState.activeScreen));
    }

    function cancelInternalDrag(): void {
        if (dragSource !== "external")
            _resetDrag();
    }

    // Hover-hold on a workspace card during any window drag previews that workspace in
    // the Stage, but only when the card belongs to the Stage's own monitor.
    onHoverWsChanged: {
        if (!dragActive || !hoverWs) {
            stagePreviewTimer.stop();
            _pendingStageWs = "";
            return;
        }
        if (!_hoverBelongsToActiveMonitor(hoverWs)) {
            stagePreviewTimer.stop();
            _pendingStageWs = "";
            stagePreviewWs = "";
            return;
        }
        if (hoverWs === stagePreviewWs) {
            stagePreviewTimer.stop();
            return;
        }
        _pendingStageWs = hoverWs;
        stagePreviewTimer.restart();
    }

    Component.onDestruction: _setDimmed("", 1.0)

    Timer {
        id: stagePreviewTimer

        interval: 380
        onTriggered: {
            if (!root.dragActive || root.hoverWs === "" || root.hoverWs !== root._pendingStageWs)
                return;
            if (root._pendingStageWs === "new") {
                root.stagePreviewWs = "";
                return;
            }
            const mon = Hypr.monitorFor(MissionControlState.activeScreen);
            if (!root._previewReturnWs)
                root._previewReturnWs = String(mon?.activeWorkspace?.address ?? "");
            root.stagePreviewWs = root._pendingStageWs;
            // Switch to external cursor polling before activating the workspace:
            // Hyprland's changeWorkspace calls releaseAllMouseButtons() on layer surfaces.
            root._grabLost = true;
            WorkspaceGroups.activateWorkspace(root._pendingStageWs, mon);
            if (root.dragSource === "external" && root.draggedAddress)
                root._setDimmed(root.draggedAddress, 0.0);
        }
    }

    Timer {
        id: pillDwellTimer

        interval: 90
        onTriggered: {
            if (!WindowDrag.active || !GlobalConfig.missionControl.enabled || !GlobalConfig.missionControl.onDrag || !root.pendingPillState || root.cloneMorphed)
                return;
            root._activateExternalClone(root.pendingPillState, true);
            root.updateExternalCursor(WindowDrag.x, WindowDrag.y);
        }
    }

    Timer {
        id: followTimer

        property string address

        interval: 100
        onTriggered: {
            if (address)
                Hypr.dispatch(`hl.dsp.focus({ window = "address:0x${address}" })`);
        }
    }

    Connections {
        // Real physical LMB release reported by Hyprland (survives releaseAllMouseButtons on workspace switch)
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "custom" && event.data === "mc-lmb-up" && root.dragActive && root.dragSource !== "external")
                root.commitDrop();
        }

        target: Hyprland
    }

    Connections {
        function onIsOpenChanged(): void {
            if (!MissionControlState.isOpen && root.dragActive) {
                root._resetDrag();
                WindowDrag.finish(true);
            }
        }

        target: MissionControlState
    }

    Connections {
        function onMoved(): void {
            root.updateExternalCursor(WindowDrag.x, WindowDrag.y);
        }

        function onFinished(cancelled: bool): void {
            pillDwellTimer.stop();
            stagePreviewTimer.stop();
            let ws = "";
            if (!cancelled && root.cloneMorphed) {
                ws = root.hoverWs;
                // Dropping on the stage targets its shown workspace; otherwise dropping
                // outside the cards cancels.
                if (!ws)
                    ws = root.hitTest("stage", root.cursorPos.x, root.cursorPos.y);
            }
            const origin = root.dragOriginWs;
            if (ws && ws !== origin)
                root._previewReturnWs = "";

            root._resetDrag();
            root.pendingPillState = null;

            if (ws && ws !== origin)
                WindowDrag.drop(ws, origin);
        }

        target: WindowDrag
    }

    Connections {
        function onIsOpenChanged(): void {
            if (!MissionControlState.isOpen && root.dragSource !== "external")
                root.cancelInternalDrag();
        }

        target: MissionControlState
    }
}
