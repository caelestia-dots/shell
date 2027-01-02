pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.services

Singleton {
    id: root

    // One group per monitor, mirroring what Hyprland has on it
    readonly property var groups: {
        const monitors = Array.from(Hypr.monitors?.values ?? []).filter(m => m && !monitorDisabled(m));
        monitors.sort((a, b) => (Number(a.x) - Number(b.x)) || (Number(a.y) - Number(b.y)) || String(a.name).localeCompare(String(b.name)));

        const allWs = Array.from(Hypr.workspaces?.values ?? []);

        return monitors.map((m, idx) => {
            const online = monitorOnline(m);
            const shortName = monitorShortName(m);
            const activeWs = String(m.activeWorkspace?.address ?? "");
            const group = {
                monitor: m,
                name: String(m.name ?? ""),
                shortName,
                label: `MONITOR ${idx + 1} · ${shortName}`,
                index: idx,
                online,
                workspaces: []
            };
            if (!online)
                return group;

            const ids = new Set(allWs.filter(w => _workspaceOwnedBy(w, m)).map(w => _normalWsId(w)).filter(n => n > 0 && n < 10000));
            if (Number(activeWs) > 0 && Number(activeWs) < 10000)
                ids.add(Number(activeWs));
            const sorted = Array.from(ids).sort((a, b) => a - b);

            group.workspaces = sorted.map(String);
            return group;
        });
    }

    // ---- Monitor identity / layout helpers ----
    // Spatial order left→right (then top→bottom), never Hyprland's monitor index, which
    // can flip between boots depending on probe order.

    function _monitorIpc(m: var): var {
        return m?.lastIpcObject ?? {};
    }

    function monitorDisabled(m: var): bool {
        return _monitorIpc(m).disabled === true;
    }

    function monitorOnline(m: var): bool {
        if (!m || monitorDisabled(m))
            return false;
        const w = Number(m.width ?? _monitorIpc(m).width ?? 0);
        const h = Number(m.height ?? _monitorIpc(m).height ?? 0);
        if (!(w > 0) || !(h > 0))
            return false;
        const modes = _monitorIpc(m).availableModes;
        if (Array.isArray(modes) && modes.length === 0)
            return false;
        return true;
    }

    function monitorShortName(m: var): string {
        const ipc = _monitorIpc(m);
        const model = String(ipc.model ?? "").trim();
        if (model)
            return model.toUpperCase();
        const desc = String(m?.description ?? ipc.description ?? "").trim();
        const parts = desc.split(/\s+/).filter(p => p.length > 0);
        if (parts.length > 0) {
            const last = parts[parts.length - 1].replace(/^[-—]+|[-—]+$/g, "");
            if (last)
                return last.toUpperCase();
        }
        return String(m?.name ?? "DISPLAY").toUpperCase();
    }

    function _workspaceOwnedBy(w: var, m: var): bool {
        if (!w || !m)
            return false;
        const owner = w.monitor;
        if (owner === m)
            return true;
        if (owner && owner.name && owner.name === m.name)
            return true;
        const ipc = w.lastIpcObject ?? {};
        const ownerName = String(ipc.monitor ?? "");
        if (ownerName && ownerName === m.name)
            return true;
        return Number(ipc.monitorID ?? -1) === Number(m.id);
    }

    function _normalWsId(w: var): int {
        const n = Number(w?.address);
        return Number.isInteger(n) && n > 0 && !Hypr.isSpecialWorkspace(w) ? n : 0;
    }

    function workspaceGroupFor(wsId: string): var {
        const id = String(wsId ?? "");
        if (!id)
            return null;
        return groups.find(g => g.workspaces.includes(id)) ?? null;
    }

    // Label for a workspace: its position on its own monitor (1, 2, 3...)
    function ordinalFor(wsId: string): int {
        const g = workspaceGroupFor(wsId);
        return g ? g.workspaces.indexOf(String(wsId)) + 1 : 0;
    }

    // Display label for a workspace: its per-monitor ordinal under sequential
    // numbering, its real ID under vanilla numbering.
    function labelFor(wsId: string): string {
        if (!GlobalConfig.missionControl.sequentialNumbering)
            return String(wsId);
        const ordinal = ordinalFor(wsId);
        return ordinal > 0 ? String(ordinal) : String(wsId);
    }

    // Workspace list for the bar pill
    function displayedWorkspaces(monitor: HyprlandMonitor): var {
        const conf = monitor ? GlobalConfig.forScreen(monitor.name).bar.workspaces : GlobalConfig.bar.workspaces;
        const own = groups.find(x => x.name === monitor?.name);
        const shown = (conf.perMonitor && own) ? [own] : groups;
        return shown.reduce((ids, g) => ids.concat(g.workspaces), []).sort((a, b) => Number(a) - Number(b));
    }

    function isWorkspaceOccupied(ws: string): bool {
        if (!ws)
            return false;
        return Hypr.toplevelsForWs(String(ws), GlobalConfig.bar.workspaces.ignoredTags).length > 0;
    }

    function workspaceMonitorName(wsId: string): string {
        const ws = Hypr.workspaceByAddress(String(wsId ?? ""));
        return String(ws?.monitor?.name ?? "");
    }

    function activateWorkspace(wsId: string, targetMonitor: var): void {
        const id = String(wsId ?? "");
        if (!id || (targetMonitor && !monitorOnline(targetMonitor)))
            return;
        Hypr.focusWorkspace(id);
    }

    // An unused ID past the last workspace, so it appears at the end of the strip
    function nextFreeId(): int {
        const ids = Array.from(Hypr.workspaces?.values ?? []).map(w => _normalWsId(w)).filter(n => n < 10000);
        return Math.max(0, ...ids) + 1;
    }
}
