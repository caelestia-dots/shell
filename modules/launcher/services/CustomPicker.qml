pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property int revision: 0
    property var items: []
    property var activeSpec: null
    property string lastQuery: ""
    property string pendingQuery: ""

    function shellQuote(str: string): string {
        return "'" + String(str).replace(/'/g, "'\\''") + "'";
    }

    function runQuery(q: string): void {
        if (!activeSpec || !activeSpec.queryCmd)
            return;

        const cmd = activeSpec.queryCmd.includes("{query}") ? activeSpec.queryCmd.split("{query}").join(shellQuote(q)) : activeSpec.queryCmd;

        if (queryProc.running)
            queryProc.running = false;
        queryProc.command = ["bash", "-c", cmd, "--", q];
        queryProc.running = true;
    }

    function reload(spec: var): void {
        debounce.stop();
        if (queryProc.running)
            queryProc.running = false;

        activeSpec = spec;
        items = [];
        lastQuery = "";
        pendingQuery = "";
        revision++;

        if (spec && (spec.minChars ?? 0) <= 0)
            runQuery("");
    }

    function updateSearch(rawText: string, spec: var): void {
        if (spec && spec !== activeSpec)
            activeSpec = spec;
        if (!activeSpec)
            return;

        const q = rawText.trim();
        const minChars = activeSpec.minChars ?? 0;

        if (q.length < minChars) {
            debounce.stop();
            if (queryProc.running)
                queryProc.running = false;
            if (items.length > 0 || lastQuery !== "") {
                items = [];
                lastQuery = "";
                revision++;
            }
            return;
        }

        if (q === lastQuery)
            return;

        pendingQuery = q;
        debounce.restart();
    }

    function query(): var {
        void revision;
        return items;
    }

    function accept(entry: var, spec: var, alternate: bool): void {
        const active = spec || activeSpec;
        if (!entry || !active)
            return;

        const template = alternate ? (active.altCmd || active.acceptCmd) : active.acceptCmd;
        if (!template)
            return;

        const value = entry.value ?? "";
        const title = entry.title ?? "";
        const subtitle = entry.subtitle ?? "";

        const hasPlaceholder = template.includes("{value}") || template.includes("{title}") || template.includes("{subtitle}");
        if (hasPlaceholder) {
            const expanded = template.split("{value}").join(shellQuote(value)).split("{title}").join(shellQuote(title)).split("{subtitle}").join(shellQuote(subtitle));
            Quickshell.execDetached(["bash", "-c", expanded]);
        } else {
            Quickshell.execDetached(["bash", "-c", template, "--", value, title, subtitle]);
        }
    }

    Timer {
        id: debounce

        interval: 120
        onTriggered: {
            root.lastQuery = root.pendingQuery;
            root.runQuery(root.pendingQuery);
        }
    }

    Process {
        id: queryProc

        stdout: StdioCollector {
            onStreamFinished: {
                const defaultIcon = root.activeSpec?.icon || "chevron_right";
                const lines = text.split("\n").filter(l => l.length > 0).slice(0, 50);
                const parsed = [];

                for (const line of lines) {
                    const parts = line.split("\t");
                    if (parts.length >= 2) {
                        parsed.push({
                            title: parts[0],
                            subtitle: parts[1] || "",
                            icon: parts[2] || defaultIcon,
                            value: parts[3] !== undefined && parts[3] !== "" ? parts[3] : parts[0],
                            badge: parts[4] || ""
                        });
                    } else {
                        parsed.push({
                            title: line,
                            subtitle: "",
                            icon: defaultIcon,
                            value: line,
                            badge: ""
                        });
                    }
                }

                root.items = parsed;
                root.revision++;
            }
        }
    }
}
