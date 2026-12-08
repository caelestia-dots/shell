pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config

QtObject {
    id: root

    required property bool opened
    property string text: ""
    property string route: ""
    property bool showKeybindings: false
    property var history: []

    readonly property string actionPrefix: GlobalConfig.launcher.actionPrefix
    readonly property string menuPrefix: GlobalConfig.launcher.menu.prefix
    readonly property bool menuAvailable: GlobalConfig.launcher.menu.enabled && menuPrefix !== "" && menuPrefix !== actionPrefix
    readonly property string menuStart: GlobalConfig.launcher.menu.defaultView ? "" : menuPrefix
    readonly property var pickerActions: ["emoji", "kaomoji", "symbol"]
    readonly property string action: {
        if (!text.startsWith(actionPrefix))
            return "";
        const end = text.indexOf(" ", actionPrefix.length);
        return end < 0 ? "" : text.slice(actionPrefix.length, end);
    }
    readonly property string view: {
        if (action === "wallpaper")
            return "wallpapers";
        if (pickerActions.includes(action))
            return "picker";
        if (action === "clipboard" && GlobalConfig.launcher.clipboard.enabled)
            return "clipboard";
        if (menuAvailable && (text.startsWith(menuPrefix) || (GlobalConfig.launcher.menu.defaultView && !text.startsWith(actionPrefix))))
            return "menu";
        return "apps";
    }
    readonly property string menuQuery: menuPrefix !== "" && text.startsWith(menuPrefix) ? text.slice(menuPrefix.length) : text

    function resetRoute(): void {
        root.route = "";
        root.history = [];
        root.showKeybindings = false;
    }

    function openMenu(path: string): bool {
        if (!root.menuAvailable)
            return false;
        root.resetTimer.stop();
        root.resetRoute();
        root.route = path.replace(/\//g, ".");
        root.text = root.menuStart;
        return true;
    }

    function openAction(name: string): void {
        if (!root.opened) {
            root.resetTimer.stop();
            root.resetRoute();
        }
        root.text = `${root.actionPrefix}${name} `;
    }

    function openSubmenu(path: string): void {
        if (root.route !== path)
            root.history = [...root.history, root.route];
        root.route = path;
        root.text = root.menuStart;
    }

    function openKeybindings(): void {
        root.showKeybindings = true;
        root.text = root.menuStart;
    }

    function back(): bool {
        if (root.showKeybindings) {
            root.showKeybindings = false;
        } else if (root.history.length > 0) {
            root.route = root.history[root.history.length - 1];
            root.history = root.history.slice(0, -1);
        } else if (root.route !== "") {
            root.route = root.route.slice(0, Math.max(0, root.route.lastIndexOf(".")));
        } else {
            return false;
        }
        return true;
    }

    function escapeAction(): bool {
        if (root.action === "" || root.text !== `${root.actionPrefix}${root.action} `)
            return false;
        if (!root.pickerActions.includes(root.action) && !["clipboard", "wallpaper", "scheme", "variant"].includes(root.action))
            return false;
        root.text = root.menuAvailable ? root.menuStart : "";
        return true;
    }

    onOpenedChanged: {
        if (opened) {
            if (resetTimer.running) {
                resetTimer.stop();
                reset();
            }
        } else {
            resetTimer.restart();
        }
    }

    function reset(): void {
        root.resetRoute();
        root.text = "";
    }

    readonly property Timer resetTimer: Timer {
        interval: 500
        onTriggered: root.reset()
    }
}
