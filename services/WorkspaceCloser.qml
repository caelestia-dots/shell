pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia
import Caelestia.I18n
import qs.components
import qs.services

Singleton {
    id: root

    // Closing a workspace asks each window to close, so apps can still prompt for unsaved work
    property string closingWs: ""
    property var releasing: [] // addresses LiveCaptures must let go of
    property HyprlandMonitor _closingMonitor: null
    property string _pendingLeaveId: ""
    property HyprlandMonitor _pendingLeaveMon: null
    property ScreenState _closingState: null
    readonly property int _closingCount: closingWs ? Hypr.toplevels.values.filter(t => t.workspace?.address === closingWs).length : 0

    function closeWorkspace(monitor: HyprlandMonitor, state: ScreenState): void {
        const id = String(monitor?.activeWorkspace?.address ?? "");
        if (!id || closingWs || MissionDrag.dragActive || WorkspaceReorder.dragWsFrom !== "" || WorkspaceReorder.reorderPaused)
            return;

        const windows = Hypr.toplevels.values.filter(t => t.workspace?.address === id);
        _closingMonitor = monitor;
        _closingState = state;
        closingWs = id;

        if (windows.length === 0) {
            _finishClose();
            return;
        }

        // Closing a window while it is being captured can crash, so release first and close shortly after
        releasing = windows.map(t => String(t.address));
        closeTimer.restart();
        dispatchTimer.restart();
    }

    function _reset(): void {
        dispatchTimer.stop();
        closeTimer.stop();
        releasing = [];
        closingWs = "";
        _closingMonitor = null;
        _closingState = null;
    }

    function _finishClose(): void {
        if (!closingWs)
            return;
        const id = closingWs;
        const monitor = _closingMonitor;
        _reset();

        WorkspacePolicy.forget(Number(id));

        // Wait briefly so WorkspacePolicy's 100ms persist timer drops persistent=true before focus leaves
        root._pendingLeaveId = id;
        root._pendingLeaveMon = monitor;
        leaveTimer.restart();
    }

    on_ClosingCountChanged: {
        // Deferred: finishing clears closingWs, which this count is bound to
        if (closingWs && _closingCount === 0 && closeTimer.running)
            Qt.callLater(root._finishClose);
    }

    // A window that is still open is probably asking something, so get out of its way
    Timer {
        id: closeTimer

        interval: 3000
        onTriggered: {
            Toaster.toast(Tr.tr("Workspace not closed"), Tr.tr("Windows still open: %1").arg(root._closingCount), "warning", Toast.Warning);
            if (root._closingState)
                root._closingState.missionControl = false;
            root._reset();
        }
    }

    Timer {
        id: leaveTimer

        interval: 150
        onTriggered: {
            const id = root._pendingLeaveId;
            const monitor = root._pendingLeaveMon;
            root._pendingLeaveId = "";
            root._pendingLeaveMon = null;
            const cur = String(monitor?.activeWorkspace?.address ?? "");
            if (!id || !monitor || cur !== id) {
                return;
            }
            const list = WorkspaceGroups.groups.find(g => g.name === monitor.name)?.workspaces ?? [];
            const i = list.indexOf(id);
            const next = list[i - 1] ?? list[i + 1];
            if (next)
                Hypr.focusWorkspace(next);
        }
    }

    Timer {
        id: dispatchTimer

        interval: 100
        onTriggered: {
            for (const address of root.releasing)
                Hypr.dispatch(`hl.dsp.window.close({ window = "address:0x${address.replace(/^0x/, "")}" })`);
        }
    }
}
