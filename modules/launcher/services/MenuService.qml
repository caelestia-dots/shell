pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.Services
import Caelestia.State
import qs.components
import qs.utils
import qs.modules.nexus
import qs.modules.launcher.services
import "MenuModel.js" as MenuModel

Singleton {
    id: root

    readonly property string bundledMenuDir: `${Quickshell.shellDir}/assets/menu`
    readonly property string bundledBinDir: `${bundledMenuDir}/bin`
    readonly property string userMenuDir: `${Paths.config}/menu`
    readonly property string userBinDir: `${userMenuDir}/bin`

    property var bundledSource: ({
            tree: null,
            error: ""
        })
    property var userSource: ({
            tree: null,
            error: ""
        })
    readonly property var tree: MenuModel.mergeTrees(bundledSource.tree, userSource.tree)
    readonly property string error: [bundledSource.error, userSource.error].filter(Boolean).join("\n")
    readonly property var options: ({
            dangerous: GlobalConfig.launcher.enableDangerousActions,
            clipboard: GlobalConfig.launcher.clipboard.enabled,
            idle: RuntimeState.inhibitIdle,
            notifications: !PersistentState.doNotDisturb
        })
    readonly property var routes: MenuModel.buildMenu(tree, conds, options)

    property var conds: ({})
    property bool _condsQueued: false

    signal conditionsReady(bool success)

    function canRequestRoute(route: string): bool {
        return !bundledSource.ready || !userSource.ready || !!MenuModel.buildMenu(tree, null, options)[route];
    }

    function updateMenuSource(file: FileView, optional: bool, readError = null): void {
        const current = optional ? root.userSource : root.bundledSource;
        let tree = current.tree;
        let message = "";
        if (optional && readError === FileViewError.FileNotFound) {
            tree = null;
        } else if (readError !== null) {
            message = Tr.tr("Could not read menu definition (%1)").arg(readError);
        } else {
            try {
                tree = MenuModel.parseJsonc(file.text());
            } catch (error) {
                message = error.message ?? String(error);
            }
        }

        const next = {
            ready: true,
            tree,
            error: message ? `${file.path}\n${message}` : ""
        };
        if (optional)
            root.userSource = next;
        else
            root.bundledSource = next;
        if (!current.ready || tree !== current.tree)
            root.evalConds();
        if (next.error && next.error !== current.error) {
            console.warn(next.error);
            Toaster.toast(Tr.tr("Menu definition error"), next.error, "error");
        }
    }

    function terminalEnv(): string {
        const term = GlobalConfig.general.apps.terminal;
        if (!term || term.length === 0)
            return "";
        return term.join("\u001f");
    }

    function breadcrumb(route: string): string {
        return root.routes[route]?.breadcrumb ?? "";
    }

    function rowsFor(query: string, route: string): var {
        return MenuModel.rowsFor(root.routes, route, query, needle => Apps.search(needle));
    }

    function enter(row: var, screenState: ScreenState): void {
        if (!row || row.disabled || !MenuModel.allowed(row.internal, root.options))
            return;

        switch (row.type) {
        case "submenu":
            screenState.navigation.openSubmenu(row.id);
            return;
        case "internal":
            if (["scheme", "wallpaper", "clipboard", "emoji", "kaomoji", "symbol"].includes(row.internal)) {
                screenState.navigation.openAction(row.internal);
                return;
            }
            root.runInternal(row.internal);
            break;
        case "item":
            root.runAction(row.action);
            condRefreshTimer.restart();
            break;
        case "app":
            Apps.launch(row.entry);
            break;
        default:
            return;
        }
        if (!row.toggle)
            screenState.launcher = false;
    }

    function runAction(action: string): void {
        if (!action)
            return;
        const term = MenuModel.shellQuote(root.terminalEnv());
        const pathExport = `export PATH=${MenuModel.shellQuote(`${root.userBinDir}:${root.bundledBinDir}`)}:"$PATH"`;
        Quickshell.execDetached(["bash", "-c", `${pathExport}; export CAELESTIA_TERMINAL_ARGS=${term}; ${action}`]);
    }

    function runInternal(name: string): void {
        switch (name) {
        case "about":
            root.runAction("menu-about");
            break;
        case "settings":
            WindowFactory.create();
            break;
        case "toggle-idle":
            RuntimeState.inhibitIdle = !RuntimeState.inhibitIdle;
            break;
        case "toggle-dnd":
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
            break;
        case "mode-light":
            Colours.setMode(ColoursImpl.Light);
            break;
        case "mode-dark":
            Colours.setMode(ColoursImpl.Dark);
            break;
        case "wallpaper-random":
            Wallpapers.setRandom();
            break;
        case "lock":
            Quickshell.execDetached(["loginctl", "lock-session"]);
            break;
        case "suspend":
        case "hibernate":
        case "logout":
        case "reboot":
        case "shutdown":
            SessionManager.exec([name === "shutdown" ? "poweroff" : name]);
            break;
        }
    }

    function evalConds(): void {
        if (!root.bundledSource.ready || !root.userSource.ready)
            return;
        if (condProc.running) {
            root._condsQueued = true;
            return;
        }
        root._condsQueued = false;
        const conds = MenuModel.conditions(Object.values(root.tree));
        if (conds.length === 0) {
            root.conds = {};
            root.conditionsReady(true);
            return;
        }

        const pathExport = `export PATH=${MenuModel.shellQuote(`${root.userBinDir}:${root.bundledBinDir}`)}:"$PATH"`;
        const script = `${pathExport}\n${conds.map((c, i) => `if ( ${c} ) >/dev/null 2>&1; then printf '%s\\t%s\\n' "${i}" true; else printf '%s\\t%s\\n' "${i}" false; fi`).join("\n")}`;
        condProc.collected = "";
        condProc.command = ["bash", "-c", script];
        condProc.condList = conds;
        condProc.running = true;
    }

    Timer {
        id: condRefreshTimer

        interval: 300
        onTriggered: root.evalConds()
    }

    FileView {
        id: bundledMenuFile

        path: `${root.bundledMenuDir}/menu.jsonc`
        watchChanges: true
        printErrors: false

        onLoaded: root.updateMenuSource(bundledMenuFile, false)
        onLoadFailed: err => root.updateMenuSource(bundledMenuFile, false, err)
        onFileChanged: reload()
    }

    FileView {
        id: userMenuFile

        path: `${root.userMenuDir}/menu.jsonc`
        watchChanges: true
        printErrors: false

        onLoaded: root.updateMenuSource(userMenuFile, true)
        onLoadFailed: err => root.updateMenuSource(userMenuFile, true, err)
        onFileChanged: reload()
    }

    Process {
        id: condProc

        property var condList: []
        property string collected: ""

        stdout: SplitParser {
            onRead: data => condProc.collected += data + "\n"
        }

        onExited: (exitCode, exitStatus) => {
            if (root._condsQueued) {
                root.evalConds();
                return;
            }
            if (exitCode !== 0 || exitStatus !== 0) {
                root.conditionsReady(false);
                return;
            }
            const map = {};
            const lines = condProc.collected.split("\n");
            for (let i = 0; i < lines.length; i++) {
                const fields = lines[i].split("\t");
                if (fields.length < 2)
                    continue;
                map[condProc.condList[Number(fields[0])]] = fields[1].trim() === "true";
            }
            root.conds = map;
            condProc.collected = "";
            root.conditionsReady(true);
        }
    }
}
