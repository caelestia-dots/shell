pragma Singleton

import Quickshell
import Caelestia.Config
import Caelestia.Models
import Caelestia.Services
import Caelestia.State
import qs.utils

Searcher {
    id: root

    property string expandedGpuMenuId: ""

    readonly property real gpuOptionRowHeight: Math.round(Tokens.font.icon.large.pointSize * 1.8) + Tokens.padding.medium * 2
    readonly property real gpuPanelHeight: Gpu.devices.length * root.gpuOptionRowHeight + Tokens.padding.small * 2

    function toggleGpuMenu(entryId: string): void {
        root.expandedGpuMenuId = root.expandedGpuMenuId === entryId ? "" : entryId;
    }

    function closeGpuMenu(): void {
        root.expandedGpuMenuId = "";
    }

    function currentGpuId(entryId: string): string {
        return root.gpuFor(entryId) || Gpu.defaultDeviceId();
    }

    function gpuIconSource(formFactor: string): string {
        return `file://${Quickshell.shellDir}/assets/gpu/${formFactor === "integrated" ? "cpu" : "graphics-card"}.svg`;
    }

    function deviceFor(entryId: string): var {
        const deviceId = PersistentState.appGpuPreferences[entryId] ?? "";
        return Gpu.devices.find(device => device.id === deviceId) ?? null;
    }

    function gpuFor(entryId: string): string {
        return root.deviceFor(entryId)?.id ?? "";
    }

    function setGpuFor(entryId: string, deviceId: string): void {
        const preferences = Object.assign({}, PersistentState.appGpuPreferences);
        if (deviceId)
            preferences[entryId] = deviceId;
        else
            delete preferences[entryId];
        PersistentState.appGpuPreferences = preferences;
    }

    function commandForGpu(command: var, deviceId: string, workingDirectory: string): var {
        const options = workingDirectory ? ["-C", workingDirectory] : [];
        const removals = [];
        const assignments = [];
        const environment = Gpu.environmentFor(deviceId);
        for (const key in environment) {
            const value = environment[key];
            if (value === "" || value === null || value === undefined)
                removals.push("-u", key);
            else
                assignments.push(`${key}=${value}`);
        }
        return ["env", ...options, ...removals, ...assignments, ...command];
    }

    function launch(entry: DesktopEntry): void {
        root.closeGpuMenu();
        appDb.incrementFrequency(entry.id);

        const deviceId = root.gpuFor(entry.id);
        if (!deviceId) {
            if (entry.runInTerminal)
                Quickshell.execDetached({
                    command: [...GlobalConfig.general.apps.terminal, `${Quickshell.shellDir}/assets/wrap_term_launch.sh`, ...entry.command],
                    workingDirectory: entry.workingDirectory
                });
            else
                entry.execute();
            return;
        }

        const command = entry.runInTerminal ? [...GlobalConfig.general.apps.terminal, `${Quickshell.shellDir}/assets/wrap_term_launch.sh`, ...entry.command] : entry.command;
        Quickshell.execDetached(root.commandForGpu(command, deviceId, entry.workingDirectory));
    }

    function search(search: string): var {
        const prefix = GlobalConfig.launcher.specialPrefix;

        if (search.startsWith(`${prefix}i `)) {
            keys = ["id", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}c `)) {
            keys = ["categories", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}d `)) {
            keys = ["comment", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}e `)) {
            keys = ["execString", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}w `)) {
            keys = ["startupClass", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}g `)) {
            keys = ["genericName", "name"];
            weights = [0.9, 0.1];
        } else if (search.startsWith(`${prefix}k `)) {
            keys = ["keywords", "name"];
            weights = [0.9, 0.1];
        } else {
            keys = ["name"];
            weights = [1];

            if (!search.startsWith(`${prefix}t `))
                return query(search).map(e => e.entry);
        }

        const results = query(search.slice(prefix.length + 2)).map(e => e.entry);
        if (search.startsWith(`${prefix}t `))
            return results.filter(a => a.runInTerminal);
        return results;
    }

    function selector(item: var): string {
        return keys.map(k => item[k]).join(" ");
    }

    list: appDb.apps
    useFuzzy: GlobalConfig.launcher.useFuzzy.apps

    AppDb {
        id: appDb

        path: `${Paths.state}/apps.sqlite`
        favouriteApps: GlobalConfig.launcher.favouriteApps
        entries: DesktopEntries.applications.values.filter(a => !Strings.testRegexList(GlobalConfig.launcher.hiddenApps, a.id))
    }
}
