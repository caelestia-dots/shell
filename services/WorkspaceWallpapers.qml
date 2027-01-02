pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.State
import qs.services

Singleton {
    id: root

    property list<string> missingWorkspaceWallpapers

    // The preview while one shows, otherwise what the screen shows
    function forScreen(screen: ShellScreen): string {
        return Wallpapers.committed ? actualForScreen(screen) : Wallpapers.current;
    }

    // What the screen shows, ignoring any preview
    function actualForScreen(screen: ShellScreen): string {
        if (GlobalConfig.background.workspaceWallpapers.enabled) {
            const wall = PersistentState.workspaceWallpapers[Hypr.monitorFor(screen)?.activeWorkspace?.name];
            if (wall && !missingWorkspaceWallpapers.includes(wall))
                return wall;
        }
        return Wallpapers.currentCommitted;
    }

    function assignToFocusedWorkspace(path: string): void {
        const name = Hypr.focusedMonitor?.activeWorkspace?.name;
        if (!name)
            return;
        const walls = Object.assign({}, PersistentState.workspaceWallpapers);
        walls[name] = path;
        PersistentState.workspaceWallpapers = walls;
    }

    function clearWorkspace(name: string): void {
        if (!(name in PersistentState.workspaceWallpapers))
            return;
        const walls = Object.assign({}, PersistentState.workspaceWallpapers);
        delete walls[name];
        PersistentState.workspaceWallpapers = walls;
    }

    function clearWorkspaces(): void {
        PersistentState.workspaceWallpapers = {};
    }

    function checkWorkspaceWallpapers(): void {
        if (!GlobalConfig.background.workspaceWallpapers.enabled)
            return;
        missingCheckProc.exec(["sh", "-c", 'for p; do [ -e "$p" ] || printf "%s\\n" "$p"; done', "sh", ...Object.values(PersistentState.workspaceWallpapers)]);
    }

    Component.onCompleted: checkWorkspaceWallpapers()

    Connections {
        // Picks from the shell land here too, since they also write the state
        function onStateWritten(path: string): void {
            if (GlobalConfig.background.workspaceWallpapers.enabled)
                root.assignToFocusedWorkspace(path);
        }

        target: Wallpapers
    }

    Connections {
        function onWorkspaceWallpapersChanged(): void {
            root.checkWorkspaceWallpapers();
        }

        target: PersistentState
    }

    Connections {
        function onEntriesChanged(): void {
            root.checkWorkspaceWallpapers();
        }

        target: Wallpapers.model
    }

    Connections {
        function onEnabledChanged(): void {
            root.checkWorkspaceWallpapers();
        }

        target: GlobalConfig.background.workspaceWallpapers
    }

    Process {
        id: missingCheckProc

        stdout: StdioCollector {
            onStreamFinished: root.missingWorkspaceWallpapers = text.split("\n").filter(p => p)
        }
    }
}
