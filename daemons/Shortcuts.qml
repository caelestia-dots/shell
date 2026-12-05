import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.State
import qs.components.misc
import qs.services
import qs.modules.nexus

Scope {
    id: root

    property bool launcherInterrupted
    readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(Hypr.focusedMonitor)

    function normaliseLauncherMode(mode: string): string {
        if (mode === "edit" || mode === "term")
            return mode;
        return "";
    }

    function openLauncherMode(mode: string): void {
        if (root.hasFullscreen)
            return;
        const screenState = ShellState.forActive();
        screenState.launcherSpec = null;
        screenState.launcherMode = normaliseLauncherMode(mode);
        screenState.launcher = true;
    }

    function toggleLauncherMode(mode: string): void {
        if (root.hasFullscreen)
            return;
        const targetMode = normaliseLauncherMode(mode);
        const screenState = ShellState.forActive();
        if (screenState.launcher && screenState.launcherMode === targetMode) {
            screenState.launcher = false;
        } else {
            screenState.launcherSpec = null;
            screenState.launcherMode = targetMode;
            screenState.launcher = true;
        }
    }

    function toggleLauncherSpec(mode: string, spec: var): void {
        if (root.hasFullscreen)
            return;
        const screenState = ShellState.forActive();
        if (screenState.launcher && screenState.launcherMode === mode && screenState.launcherSpec?.id === spec.id) {
            screenState.launcher = false;
        } else {
            screenState.launcherSpec = spec;
            screenState.launcherMode = mode;
            screenState.launcher = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "nexus"
        description: "Open nexus"
        onPressed: WindowFactory.create()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "showall"
        description: "Toggle launcher, dashboard and osd"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const v = ShellState.forActive();
            v.launcher = v.dashboard = v.osd = v.utilities = !(v.launcher || v.dashboard || v.osd || v.utilities);
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "dashboard"
        description: "Toggle dashboard"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.dashboard = !screenState.dashboard;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "session"
        description: "Toggle session menu"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.session = !screenState.session;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcher"
        description: "Toggle launcher"
        onPressed: root.launcherInterrupted = false
        onReleased: {
            if (!root.launcherInterrupted && !root.hasFullscreen) {
                const screenState = ShellState.forActive();
                if (screenState.launcher && screenState.launcherMode !== "") {
                    screenState.launcherSpec = null;
                    screenState.launcherMode = "";
                } else {
                    if (!screenState.launcher) {
                        screenState.launcherSpec = null;
                        screenState.launcherMode = "";
                    }
                    screenState.launcher = !screenState.launcher;
                }
            }
            root.launcherInterrupted = false;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcherEdit"
        description: "Toggle launcher in editor path picker mode"
        onPressed: root.toggleLauncherMode("edit")
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcherTerm"
        description: "Toggle launcher in terminal path picker mode"
        onPressed: root.toggleLauncherMode("term")
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcherInterrupt"
        description: "Interrupt launcher keybind"
        onPressed: root.launcherInterrupted = true
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "sidebar"
        description: "Toggle sidebar"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (!screenState || !Config.forScreen(screenState.modelData.name).sidebar.enabled)
                return;
            screenState.sidebar = !screenState.sidebar;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "utilities"
        description: "Toggle utilities"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.utilities = !screenState.utilities;
        }
    }

    InternalIpc.Handler {
        function toggle(drawer: string): void {
            if (list().split("\n").includes(drawer)) {
                if (root.hasFullscreen && ["launcher", "session", "dashboard"].includes(drawer))
                    return;
                const screenState = ShellState.forActive();
                if (drawer === "launcher" && !screenState.launcher) {
                    screenState.launcherSpec = null;
                    screenState.launcherMode = "";
                }
                screenState[drawer] = !screenState[drawer];
            } else {
                console.warn(lc, `Drawer "${drawer}" does not exist`);
            }
        }

        function list(): string {
            const screenState = ShellState.forActive();
            return Object.keys(screenState).filter(k => typeof screenState[k] === "boolean").join("\n");
        }

        function isOpen(drawer: string): string {
            const screenState = ShellState.forActive();
            if (typeof screenState[drawer] !== "boolean")
                return "unknown";
            return screenState[drawer] ? "1" : "0";
        }

        target: "drawers"
    }

    InternalIpc.Handler {
        function open(mode: string): void {
            root.openLauncherMode(mode);
        }

        function toggle(mode: string): void {
            root.toggleLauncherMode(mode);
        }

        function pick(filter: string, placeholder: string, icon: string, command: string, altCommand: string): void {
            root.toggleLauncherSpec("pick", {
                id: `pick:${filter}:${placeholder}:${command}:${altCommand}`,
                filter: filter || "all",
                placeholder: placeholder || "Select path...",
                icon: icon || "folder_open",
                command,
                altCommand
            });
        }

        function custom(placeholder: string, icon: string, minChars: int, queryCmd: string, acceptCmd: string, altCmd: string): void {
            root.toggleLauncherSpec("custom", {
                id: `custom:${placeholder}:${queryCmd}:${acceptCmd}`,
                placeholder: placeholder || "Search...",
                icon: icon || "manage_search",
                minChars: Math.max(0, minChars),
                queryCmd,
                acceptCmd,
                altCmd
            });
        }

        function close(): void {
            const screenState = ShellState.forActive();
            screenState.launcher = false;
        }

        target: "launcher"
    }

    InternalIpc.Handler {
        function open(): void {
            WindowFactory.create();
        }

        target: "nexus"
    }

    InternalIpc.Handler {
        function info(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Info);
        }

        function success(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Success);
        }

        function warn(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Warning);
        }

        function error(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Error);
        }

        target: "toaster"
    }

    InternalIpc.Handler {
        function random(): void {
            Wallpapers.setRandom();
        }

        function pause(): void {
            PersistentState.wallpaperPlaying = false;
        }

        function play(): void {
            PersistentState.wallpaperPlaying = true;
        }

        function togglePlaying(): void {
            PersistentState.wallpaperPlaying = !PersistentState.wallpaperPlaying;
        }

        function isPlaying(): bool {
            return PersistentState.wallpaperPlaying;
        }

        target: "wallpaper"
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.shortcuts"
        defaultLogLevel: LoggingCategory.Info
    }
}
