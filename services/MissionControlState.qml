pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

Singleton {
    id: root

    // Read by hypr/shell.lua to know when to forward Shift
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    readonly property string openFlagPath: `${runtimeDir}/caelestia-mc-open`

    // Active Mission Control screen state. Stays pinned while any overview is open so
    // cross-monitor drops (which may move compositor focus) don't close the overview.
    property ScreenState pinnedState: null
    readonly property ScreenState activeState: {
        if (pinnedState && pinnedState.missionControl)
            return pinnedState;
        const focused = ShellState.forActive();
        if (focused?.missionControl)
            return focused;
        return ShellState.openMissionControlState() ?? focused;
    }
    readonly property ShellScreen activeScreen: activeState?.modelData ?? null
    readonly property bool isOpen: (activeState?.missionControl ?? false) && GlobalConfig.missionControl.enabled

    // Shift + Drag workspace reorder state
    property bool shiftLeft: false
    property bool shiftRight: false
    property bool shiftQml: false
    readonly property bool shiftHeld: isOpen && (shiftLeft || shiftRight || shiftQml)

    // Super held disables invisible stage grab handles so Hyprland handles native tiling drag
    property bool superHeld: false

    // Hint chip state
    property bool closeComboHeld: false

    // Compaction (WorkspacePolicy) waits while anything is being dragged or MC is open
    readonly property real edgePad: 25 // extra work-area padding while Mission Control is open
    readonly property bool freezeCompaction: MissionDrag.dragActive || WindowDrag.active || WorkspaceReorder.dragWsFrom !== "" || WorkspaceReorder.reorderPaused || isOpen

    // Cards currently scaling/fading out (per-screen strips sum here);
    // LiveCaptures defers its recapture wave while this is non-zero
    property int cardExitDepth: 0

    // Shared wallpaper URL derived from Wallpapers singleton
    readonly property string wallpaperPath: Wallpapers.current ?? ""
    readonly property bool wallpaperIsVideo: /\.(mp4|mkv|webm|mov|avi|gif)$/i.test(wallpaperPath)
    readonly property string wallpaperUrl: {
        const p = wallpaperPath.trim();
        if (!p)
            return "";
        return "file://" + p.split("/").map(encodeURIComponent).join("/");
    }

    // Window captures owned by LiveCaptures, keyed "pool/screen/address"
    property var _captures: ({})
    property int _captureRevision

    property int _savedGapsIn: -1
    property int _savedNoWarps: -1

    function captureFor(screen: ShellScreen, toplevel: HyprlandToplevel, pool: string): Item {
        void _captureRevision;
        if (!screen || !toplevel)
            return null;
        const exact = _captures[`${pool}/${screen.name}/${toplevel.address}`];
        if (exact)
            return exact;
        // LiveCaptures instances only capture their own monitor's windows;
        // fall back to another screen's capture (e.g. cross-monitor drag clone)
        const suffix = `/${toplevel.address}`;
        for (const key in _captures) {
            if (key.startsWith(`${pool}/`) && key.endsWith(suffix))
                return _captures[key];
        }
        return null;
    }

    function setCapture(key: string, item: Item): void {
        _captures[key] = item;
        _captureRevision++;
    }

    function removeCapture(key: string, item: Item): void {
        if (_captures[key] !== item)
            return;
        delete _captures[key];
        _captureRevision++;
    }

    // Shared scaled-rect layout helper for both small cards and fullscreen preview stage
    function scaledRect(ipc: var, screen: ShellScreen, containerW: real, containerH: real): rect {
        if (!ipc?.at || !ipc?.size || !screen || screen.width <= 0 || screen.height <= 0 || containerW <= 0 || containerH <= 0)
            return Qt.rect(0, 0, 0, 0);
        const scale = Math.min(containerW / screen.width, containerH / screen.height);
        const offsetX = (containerW - screen.width * scale) / 2;
        const offsetY = (containerH - screen.height * scale) / 2;
        return Qt.rect(offsetX + (ipc.at[0] - screen.x) * scale, offsetY + (ipc.at[1] - screen.y) * scale, ipc.size[0] * scale, ipc.size[1] * scale);
    }

    function focusWindowAndClose(address: string, state: ScreenState): void {
        const cleanAddr = String(address ?? "").replace(/^0x/, "");
        if (state)
            state.missionControl = false;
        if (cleanAddr)
            Hypr.dispatch(`hl.dsp.focus({ window = "address:0x${cleanAddr}" })`);
    }

    function setShift(side: string, down: bool): void {
        if (!down) {
            if (side === "l")
                shiftLeft = false;
            else if (side === "r")
                shiftRight = false;
            else {
                shiftLeft = false;
                shiftRight = false;
            }
            return;
        }
        if (!isOpen)
            return;
        if (side === "l")
            shiftLeft = true;
        else if (side === "r")
            shiftRight = true;
    }

    function setQmlShift(down: bool): void {
        shiftQml = down && isOpen;
    }

    function _syncOpenFlag(open: bool): void {
        if (open)
            Quickshell.execDetached(["sh", "-c", 'printf 1 > "$1"', "mc-flag", openFlagPath]);
        else
            Quickshell.execDetached(["rm", "-f", openFlagPath]);
    }

    function _syncGaps(open: bool): void {
        if (open) {
            if (_savedGapsIn < 0) {
                const raw = String(Hypr.options["general:gaps_in"] ?? "5").trim().split(/\s+/)[0];
                const parsed = parseInt(raw, 10);
                _savedGapsIn = Number.isFinite(parsed) ? parsed : 5;
            }
            if (_savedNoWarps < 0) {
                const rawW = String(Hypr.options["cursor:no_warps"] ?? "false").trim().toLowerCase();
                _savedNoWarps = (rawW === "true" || rawW === "1") ? 1 : 0;
            }
            const mcGapsIn = Math.max(_savedGapsIn + 9, 14);
            Hypr.extras.batchMessage([`eval hl.config({ general = { gaps_in = ${mcGapsIn} }, cursor = { no_warps = true } })`]);
        } else if (_savedGapsIn >= 0 || _savedNoWarps >= 0) {
            const parts = [];
            if (_savedGapsIn >= 0) {
                parts.push(`general = { gaps_in = ${_savedGapsIn} }`);
                _savedGapsIn = -1;
            }
            if (_savedNoWarps >= 0) {
                parts.push(`cursor = { no_warps = ${_savedNoWarps === 1 ? "true" : "false"} }`);
                _savedNoWarps = -1;
            }
            Hypr.extras.batchMessage([`eval hl.config({ ${parts.join(", ")} })`]);
        }
    }

    Component.onCompleted: _syncOpenFlag(isOpen)

    onIsOpenChanged: {
        _syncOpenFlag(isOpen);
        _syncGaps(isOpen);
        if (!isOpen) {
            shiftLeft = false;
            shiftRight = false;
            shiftQml = false;
            superHeld = false;
            closeComboHeld = false;
            pinnedState = null;
        }
    }

    Component.onDestruction: {
        _syncGaps(false);
        Quickshell.execDetached(["rm", "-f", openFlagPath]);
    }
}
