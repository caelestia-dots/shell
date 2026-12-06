pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.I18n
import qs.services

Singleton {
    id: root

    property string primaryName: ""
    property string secondaryName: ""
    property bool primaryIsLaptop: false
    readonly property bool hasMultiple: primaryName.length > 0 && secondaryName.length > 0

    property string activeMode: "extend"
    property string requestedMode: ""
    readonly property string currentMode: requestedMode || activeMode

    property bool pendingRefresh: false
    readonly property var bestModes: new Map()
    readonly property var scales: new Map()

    readonly property string modeLabel: {
        switch (currentMode) {
        case "primary":
            return primaryIsLaptop ? Tr.trCtx("Laptop only", "display mode") : Tr.trCtx("Primary only", "display mode");
        case "secondary":
            return primaryIsLaptop ? Tr.trCtx("External only", "display mode") : Tr.trCtx("Secondary only", "display mode");
        case "mirror":
            return Tr.trCtx("Duplicate", "display mode");
        default:
            return Tr.trCtx("Extend", "display mode");
        }
    }

    function pickBestMode(availableModes: var): string {
        if (!availableModes?.length)
            return "";
        let bestPixels = -1;
        let bestHz = -1;
        let bestStr = "";
        for (const entry of availableModes) {
            const match = /^(\d+)x(\d+)@([0-9.]+)Hz$/.exec(entry);
            if (!match)
                continue;
            const w = parseInt(match[1], 10);
            const h = parseInt(match[2], 10);
            const hz = parseFloat(match[3]);
            const pixels = w * h;
            if (pixels > bestPixels || (pixels === bestPixels && hz > bestHz)) {
                bestPixels = pixels;
                bestHz = hz;
                bestStr = `${w}x${h}@${hz.toFixed(2)}`;
            }
        }
        return bestStr;
    }

    function bestModeFor(name: string): string {
        return bestModes.get(name) ?? "preferred";
    }

    function scaleFor(name: string, fallbackAuto: bool): string {
        const s = scales.get(name);
        if (s !== undefined && s > 0)
            return String(s);
        return fallbackAuto ? '"auto"' : "1";
    }

    function isMirror(m: var): bool {
        return m.mirrorOf !== undefined && String(m.mirrorOf) !== "none" && String(m.mirrorOf) !== "-1";
    }

    function refresh(): void {
        if (probeProc.running) {
            pendingRefresh = true;
            return;
        }
        probeProc.running = true;
    }

    function setMode(mode: string): void {
        if (!hasMultiple || mode === currentMode)
            return;

        requestedMode = mode;
        settleTimer.restart();
        applyMode(mode);
    }

    function applyMode(mode: string): void {
        const pName = Hypr.luaString(primaryName);
        const sName = Hypr.luaString(secondaryName);
        const pMode = Hypr.luaString(bestModeFor(primaryName));
        const sMode = Hypr.luaString(bestModeFor(secondaryName));
        const pScale = scaleFor(primaryName, primaryIsLaptop);
        const sScale = scaleFor(secondaryName, false);
        const sMirror = Hypr.luaString(mode === "mirror" ? primaryName : "");

        const enableP = `eval hl.monitor({ output = ${pName}, mode = ${pMode}, position = "0x0", scale = ${pScale}, disabled = false, mirror = "" })`;
        const enableS = `eval hl.monitor({ output = ${sName}, mode = ${sMode}, position = "auto", scale = ${sScale}, disabled = false, mirror = ${sMirror} })`;

        const msgs = [];
        if (mode === "secondary")
            msgs.push(enableS, `eval hl.monitor({ output = ${pName}, disabled = true })`);
        else if (mode === "primary")
            msgs.push(enableP, `eval hl.monitor({ output = ${sName}, disabled = true })`);
        else
            msgs.push(enableP, enableS);

        Hypr.extras.batchMessage(msgs);
        refreshTimer.restart();
    }

    Component.onCompleted: refresh()

    Timer {
        id: settleTimer

        interval: 3000
        onTriggered: {
            root.requestedMode = "";
            root.refresh();
        }
    }

    Timer {
        id: refreshTimer

        interval: 400
        onTriggered: root.refresh()
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (n === "monitoradded" || n === "monitoraddedv2" || n === "monitorremoved" || n === "monitorremovedv2" || n === "configreloaded")
                refreshTimer.restart();
            // A mirror target must be active first; re-apply once when it comes back
            if (n === "monitoraddedv2" && root.requestedMode === "mirror")
                root.applyMode("mirror");
        }

        target: Hyprland
    }

    Connections {
        function onValuesChanged(): void {
            refreshTimer.restart();
        }

        target: Hypr.monitors
    }

    // Hyprland does not emit monitoradded for disabled outputs
    Process {
        running: true
        command: ["udevadm", "monitor", "--udev", "--subsystem-match=drm"]
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("UDEV"))
                    refreshTimer.restart();
            }
        }
    }

    Process {
        id: probeProc

        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const raw = JSON.parse(text);
                    const list = raw.filter(m => m?.name && !m.name.startsWith("FALLBACK") && !m.name.startsWith("HEADLESS"));

                    for (const m of list) {
                        if (m.width > 0 && m.height > 0 && m.refreshRate > 0) {
                            root.bestModes.set(m.name, `${m.width}x${m.height}@${m.refreshRate.toFixed(2)}`);
                        } else if (!root.bestModes.has(m.name)) {
                            const best = root.pickBestMode(m.availableModes);
                            if (best.length > 0)
                                root.bestModes.set(m.name, best);
                        }
                        if (!m.disabled && m.scale > 0)
                            root.scales.set(m.name, m.scale);
                    }

                    const laptop = list.find(m => /^(eDP|LVDS|DSI)/i.test(m.name)) ?? null;
                    const primary = laptop ?? list[0] ?? null;
                    const secondary = list.find(m => m !== primary) ?? null;

                    root.primaryName = primary ? primary.name : "";
                    root.secondaryName = secondary ? secondary.name : "";
                    root.primaryIsLaptop = laptop !== null;

                    if (primary && secondary) {
                        let detected = "extend";
                        if (primary.disabled && !secondary.disabled)
                            detected = "secondary";
                        else if (secondary.disabled && !primary.disabled)
                            detected = "primary";
                        else if (root.isMirror(primary) || root.isMirror(secondary))
                            detected = "mirror";

                        root.activeMode = detected;
                        if (root.requestedMode === detected) {
                            root.requestedMode = "";
                            settleTimer.stop();
                        }
                    } else {
                        root.requestedMode = "";
                        settleTimer.stop();
                    }
                } catch (e) {
                    console.warn("Displays: failed to parse hyprctl monitors:", e);
                }

                if (root.pendingRefresh) {
                    root.pendingRefresh = false;
                    refreshTimer.restart();
                }
            }
        }
    }
}
