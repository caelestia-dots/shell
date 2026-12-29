pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.Config
import qs.services

// Mission control off hands workspaces to vanilla Hyprland: no compaction and
// no held workspaces, so emptied ones are dropped by the compositor and IDs
// stay put. While it is enabled, one setting
// (GlobalConfig.missionControl.dynamicWorkspaces) decides what happens to
// emptied workspaces. Windows never change monitor either way.
//
// OFF: a workspace that has held a window stays when emptied, and nothing is
//      renumbered.
// ON:  emptied workspaces go away and the remaining IDs close up.
Singleton {
    id: root

    readonly property bool compaction: GlobalConfig.missionControl.enabled && GlobalConfig.missionControl.dynamicWorkspaces
    property int _passes: 0
    property var _keep: ({}) // workspace ID -> monitor, while compaction is off
    property var _dropped: ({}) // workspace IDs closed on purpose, until reused
    property string _sent: ""

    // Pure planner. wss: [{id, wins: [address]}], normal workspaces only.
    // wss entries may be persistent. shown: the workspace ID on each monitor. focused: the focused one.
    function plan(wss: var, shown: var, focused: int): var {
        // An empty workspace that still exists keeps its number
        const reserved = new Set(wss.filter(w => w.wins.length === 0 && (w.persistent || shown.includes(w.id))).map(w => w.id));
        const occupied = wss.filter(w => w.wins.length > 0).sort((a, b) => a.id - b.id);

        const ops = [];
        let focusedTo = 0;
        let switched = false;
        let next = 0;
        // Ascending, so every target is at or below its source and already vacated
        for (const w of occupied) {
            next++;
            while (reserved.has(next))
                next++;
            if (w.id === next)
                continue;
            for (const addr of w.wins)
                ops.push({
                    move: addr,
                    to: next
                });
            // A workspace on screen is followed at once, otherwise its emptied
            // number stays on that monitor and could swallow a later move
            if (shown.includes(w.id)) {
                ops.push({
                    focus: next
                });
                switched = true;
            }
            if (w.id === focused)
                focusedTo = next;
        }

        // Put focus back where it was
        if (switched)
            ops.push({
                focus: focusedTo || focused
            });
        return ops;
    }

    function _snapshot(): var {
        const tops = Array.from(Hypr.toplevels?.values ?? []);
        return {
            wss: Array.from(Hypr.workspaces?.values ?? []).filter(w => Number(w?.address) > 0 && !Hypr.isSpecialWorkspace(w)).map(w => ({
                        id: Number(w.address),
                        mon: String(w.monitor?.name ?? ""),
                        persistent: w.lastIpcObject?.ispersistent === true,
                        wins: tops.filter(t => t.workspace?.address === w.address).map(t => String(t.address).replace(/^0x/, ""))
                    })),
            shown: Array.from(Hypr.monitors?.values ?? []).filter(m => WorkspaceGroups.monitorOnline(m)).map(m => Number(m.activeWorkspace?.address ?? 0)),
            focused: Number(Hypr.focusedMonitor?.activeWorkspace?.address ?? 0)
        };
    }

    // Stop holding a workspace the user closed
    function forget(id: int): void {
        root._dropped[id] = true;
        persist.restart();
    }

    // Hyprland drops empty workspaces unless a persistent rule holds them. Each
    // rule names its monitor, or Hyprland may pull it to the focused one.
    function _syncPersistence(): void {
        if (WorkspaceReorder.reorderPaused || ruleProc.running)
            return;
        const wss = root._snapshot().wss;
        if (wss.length === 0)
            return;

        // Mission control off still runs the sync so the empty want disables
        // every held rule; the Lua registry, not _keep, tracks what exists.
        const held = GlobalConfig.missionControl.enabled && !root.compaction;
        const keep = held ? Object.assign({}, root._keep) : {};
        if (held) {
            for (const w of wss) {
                if (w.wins.length > 0)
                    delete root._dropped[w.id];
                if (root._dropped[w.id]) {
                    delete keep[w.id];
                    continue;
                }
                if (w.mon && (keep[w.id] !== undefined || w.wins.length > 0 || w.persistent))
                    keep[w.id] = w.mon;
            }
        }
        root._keep = keep;

        const want = Object.keys(keep).map(id => `["${id}"]=${Hypr.luaString(keep[id])}`).join(",");
        if (want === root._sent)
            return;
        root._sent = want;
        ruleProc.command = ["hyprctl", "eval", `local rules=rawget(_G,"caelestia_ws_rules") or {}; _G.caelestia_ws_rules=rules; local want={${want}}; for id,r in pairs(rules) do if want[id]~=r.mon then pcall(function() r.rule:set_enabled(false) end); rules[id]=nil end end; for id,mon in pairs(want) do if not rules[id] then local ok,rule=pcall(hl.workspace_rule,{ workspace = id, monitor = mon, persistent = true }); if ok and rule then rule:set_enabled(true); rules[id]={ rule = rule, mon = mon } end end end`];
        ruleProc.running = true;
    }

    function schedule(): void {
        if (root.compaction && !MissionControlState.freezeCompaction)
            debounce.restart();
    }

    function _compact(): void {
        if (!root.compaction || MissionControlState.freezeCompaction)
            return;
        const state = root._snapshot();
        const ops = root.plan(state.wss, state.shown, state.focused);
        if (ops.length === 0) {
            root._passes = 0;
            return;
        }
        // Stop rather than loop if Hyprland refuses to settle
        if (++root._passes > 4) {
            console.warn("WorkspacePolicy: compaction did not settle", JSON.stringify(state));
            root._passes = 0;
            return;
        }
        for (const op of ops) {
            if (op.move)
                Hypr.moveWindowToWorkspace(op.move, op.to, false);
            else
                Hypr.focusWorkspace(op.focus);
        }
        settle.restart();
    }

    Process {
        id: ruleProc

        // Catch up with anything that changed while this was running
        // qmllint disable signal-handler-parameters
        onExited: () => persist.restart()
        // qmllint enable signal-handler-parameters
    }

    Timer {
        id: persist

        interval: 100
        onTriggered: root._syncPersistence()
    }

    Timer {
        id: debounce

        interval: 150
        onTriggered: root._compact()
    }

    Timer {
        id: settle

        interval: 200
        onTriggered: {
            Hyprland.refreshWorkspaces();
            Hyprland.refreshToplevels();
            Hyprland.refreshMonitors();
            root.schedule();
        }
    }

    // Covers startup, before any event has arrived
    Timer {
        interval: 800
        running: true
        onTriggered: {
            persist.restart();
            root.schedule();
        }
    }

    Connections {
        function onDynamicWorkspacesChanged(): void {
            root._passes = 0;
            persist.restart();
            if (root.compaction)
                root.schedule();
            else
                debounce.stop();
        }

        target: GlobalConfig.missionControl
    }

    Connections {
        function onEnabledChanged(): void {
            // Leaving mission control hands workspaces back to vanilla Hyprland:
            // forget local bookkeeping and let the next sync disable every held
            // rule, so emptied workspaces are destroyed. Re-enabling rebuilds and
            // sweeps as usual.
            root._passes = 0;
            root._keep = {};
            root._dropped = {};
            debounce.stop();
            persist.restart();
            if (GlobalConfig.missionControl.enabled)
                root.schedule();
        }

        target: GlobalConfig.missionControl
    }

    Connections {
        function onReorderPausedChanged(): void {
            persist.restart();
        }

        target: WorkspaceReorder
    }

    Connections {
        function onFreezeCompactionChanged(): void {
            if (MissionControlState.freezeCompaction)
                debounce.stop();
            else
                root.schedule();
        }

        target: MissionControlState
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            // A reload starts a fresh Lua state, so the rules must be sent again
            if (event.name === "configreloaded") {
                root._sent = "";
                persist.restart();
            }
            // Named events only: title and focus chatter would keep restarting the debounce
            if (["openwindow", "closewindow", "movewindow", "workspace", "focusedmon", "moveworkspace", "destroyworkspace", "monitoradded", "monitorremoved"].includes(String(event.name))) {
                persist.restart();
                root.schedule();
            }
        }

        target: Hyprland
    }
}
