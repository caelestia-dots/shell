pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.services

Singleton {
    id: root

    property string dragWsFrom: ""
    property string dragWsTarget: ""
    property string dragWsScreen: ""
    property point dragWsPos: Qt.point(0, 0)
    property size dragWsSize: Qt.size(0, 0)
    property bool reorderPaused: false

    // Workspace reorder drag helpers
    function beginWsReorder(wsId: string, screen: ShellScreen, winPos: point, cardSize: size): void {
        dragWsFrom = wsId;
        dragWsTarget = "";
        dragWsScreen = screen?.name ?? "";
        dragWsPos = Qt.point((screen?.x ?? 0) + winPos.x, (screen?.y ?? 0) + winPos.y);
        dragWsSize = cardSize;
    }

    function updateWsReorder(screen: ShellScreen, winPos: point, targetWs: string): void {
        dragWsPos = Qt.point((screen?.x ?? 0) + winPos.x, (screen?.y ?? 0) + winPos.y);
        dragWsTarget = targetWs;
    }

    function clearWsReorder(): void {
        dragWsFrom = "";
        dragWsTarget = "";
        dragWsScreen = "";
        dragWsSize = Qt.size(0, 0);
    }

    // Swaps two workspaces' windows; compaction waits (reorderPaused)
    function reorderWorkspaces(fromId: int, toId: int): void {
        if (reorderPaused || fromId <= 0 || toId <= 0 || fromId === toId)
            return;

        const fromKey = String(fromId);
        const toKey = String(toId);
        // Reordering (swapping the two sets of windows) is only meaningful
        // inside one monitor's group; cross-monitor moves are ordinary drops.
        const fromWs = Hypr.workspaceByAddress(fromKey);
        const toWs = Hypr.workspaceByAddress(toKey);
        if (!fromWs || !toWs || !fromWs.monitor || !toWs.monitor || fromWs.monitor.name !== toWs.monitor.name)
            return;
        const fromWins = Hypr.toplevels.values
            .filter(t => t.workspace?.address === fromKey)
            .map(t => String(t.address).replace(/^0x/, ""))
            .filter(Boolean);
        const toWins = Hypr.toplevels.values
            .filter(t => t.workspace?.address === toKey)
            .map(t => String(t.address).replace(/^0x/, ""))
            .filter(Boolean);

        if (fromWins.length === 0)
            return;

        const activeNum = Number(MissionControlState.activeScreen ? Hypr.monitorFor(MissionControlState.activeScreen)?.activeWorkspace?.address : 0);
        let newFocus = "";
        if (activeNum === fromId)
            newFocus = toKey;
        else if (activeNum === toId)
            newFocus = fromKey;

        // Both lists were read up front, so each window moves once and no spare workspace is needed
        reorderPaused = true;
        for (const addr of fromWins)
            Hypr.moveWindowToWorkspace(addr, toKey, false);
        for (const addr of toWins)
            Hypr.moveWindowToWorkspace(addr, fromKey, false);
        if (newFocus)
            Hypr.focusWorkspace(newFocus);
        settle.restart();
    }

    // Holds compaction off until Hyprland has applied the moves
    Timer {
        id: settle

        interval: 200
        onTriggered: {
            root.reorderPaused = false;
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
        }
    }

    Connections {
        function onIsOpenChanged(): void {
            if (!MissionControlState.isOpen)
                root.clearWsReorder();
        }

        target: MissionControlState
    }
}
