import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.State
import qs.components
import qs.components.misc
import qs.services
import qs.modules.nexus
import qs.modules.launcher.services

Scope {
    id: root

    property int menuRequest: 0
    property string menuResult: "cancelled"
    property string menuRoute: ""
    property ScreenState menuScreen: null
    property bool launcherInterrupted
    readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(Hypr.focusedMonitor)

    function cancelMenuRequest(): void {
        menuTimeout.stop();
        root.menuScreen = null;
        root.menuRequest++;
        root.menuResult = "cancelled";
    }

    // Opens the launcher in the given mode (i.e. "emoji"), or closes it if it's already in that mode
    function togglePicker(mode: string): void {
        if (hasFullscreen || !GlobalConfig.launcher.enabled)
            return;

        const screenState = ShellState.forActive();
        if (!screenState)
            return;
        if (screenState.launcher && screenState.navigation.action === mode) {
            screenState.launcher = false;
        } else {
            screenState.navigation.openAction(mode);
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
                screenState.launcher = !screenState.launcher;
            }
            root.launcherInterrupted = false;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "emoji"
        description: "Toggle emoji picker"
        onPressed: root.togglePicker("emoji")
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "kaomoji"
        description: "Toggle kaomoji picker"
        onPressed: root.togglePicker("kaomoji")
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "symbol"
        description: "Toggle symbol picker"
        onPressed: root.togglePicker("symbol")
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
        name: "menu"
        description: "Toggle launcher menu"
        onPressed: if (!root.hasFullscreen)
            menu.toggle()
    }

    Timer {
        id: menuTimeout

        interval: 5000
        onTriggered: {
            root.menuScreen = null;
            root.menuResult = "timeout";
        }
    }

    Connections {
        function onConditionsReady(success: bool): void {
            if (!menuTimeout.running)
                return;
            menuTimeout.stop();
            const screen = root.menuScreen;
            root.menuScreen = null;
            if (!success || !screen) {
                root.menuResult = "error";
            } else if (!GlobalConfig.launcher.enabled || !MenuService.routes[root.menuRoute] || !screen.navigation.openMenu(root.menuRoute)) {
                root.menuResult = "disabled";
            } else {
                screen.launcher = true;
                root.menuResult = "ok";
            }
        }

        target: MenuService
    }

    InternalIpc.Handler {
        id: menu

        function open(route: string): string {
            root.cancelMenuRequest();
            if (!GlobalConfig.launcher.enabled)
                return "disabled";
            const screenState = ShellState.forActive();
            if (!screenState)
                return "error";
            const path = route.replace(/\//g, ".");
            if (!screenState.navigation.menuAvailable || (path && !MenuService.canRequestRoute(path)))
                return "disabled";
            if (path) {
                root.menuScreen = screenState;
                root.menuRoute = path;
                root.menuResult = "pending";
                menuTimeout.start();
                MenuService.evalConds();
                return menuTimeout.running ? "pending:" + root.menuRequest : root.menuResult;
            }
            screenState.navigation.openMenu("");
            screenState.launcher = true;
            return "ok";
        }

        function openResult(request: string): string {
            return request === String(root.menuRequest) ? root.menuResult : "cancelled";
        }

        function toggle(): string {
            const screenState = ShellState.forActive();
            if (!screenState?.launcher)
                return menu.open("");
            root.cancelMenuRequest();
            if (!GlobalConfig.launcher.enabled || !screenState.navigation.menuAvailable)
                return "disabled";
            screenState.launcher = false;
            return "ok";
        }

        function refresh(): string {
            MenuService.evalConds();
            return "ok";
        }

        target: "menu"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clipboard"
        description: "Toggle clipboard history"
        onPressed: if (GlobalConfig.launcher.clipboard.enabled)
            root.togglePicker("clipboard")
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
