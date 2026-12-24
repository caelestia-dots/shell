pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.Services
import qs.services
import qs.utils
import qs.modules.launcher

Searcher {
    id: root

    function transformSearch(search: string): string {
        return search.slice(GlobalConfig.launcher.actionPrefix.length);
    }

    function allowed(action: var): bool {
        if (!action.enabled || (action.dangerous && !GlobalConfig.launcher.enableDangerousActions))
            return false;
        const command = action.command;
        if (command[0] === "openMenu")
            return GlobalConfig.launcher.menu.enabled;
        if (command[0] === "autocomplete" && command[1] === "clipboard")
            return GlobalConfig.launcher.clipboard.enabled;
        return true;
    }

    list: variants.instances
    useFuzzy: GlobalConfig.launcher.useFuzzy.actions

    Variants {
        id: variants

        model: GlobalConfig.launcher.actions.values.filter(action => root.allowed(action))

        Action {}
    }

    component Action: QtObject {
        required property var modelData
        readonly property string name: modelData.name ? Tr.trMarked(modelData.name) : Tr.trCtx("Unnamed", "launcher action with no name")
        readonly property string desc: modelData.description ? Tr.trMarked(modelData.description) : Tr.trCtx("No description", "launcher action with no description")
        readonly property string icon: modelData.icon ?? "help_outline"
        readonly property list<string> command: modelData.command ?? []
        readonly property bool enabled: modelData.enabled ?? true
        readonly property bool dangerous: modelData.dangerous ?? false

        function onClicked(list: AppList): void {
            if (command.length === 0 || !root.allowed(modelData))
                return;

            if (command[0] === "autocomplete" && command.length > 1) {
                list.screenState.navigation.openAction(command[1]);
            } else if (command[0] === "openMenu") {
                list.screenState.navigation.openMenu("");
            } else if (command[0] === "setMode" && command.length > 1) {
                list.screenState.launcher = false;
                Colours.setMode(command[1] === "light" ? ColoursImpl.Light : ColoursImpl.Dark);
            } else if (command[0] === "ipc" && command.length > 2) {
                list.screenState.launcher = false;
                InternalIpc.call(command[1], command[2], command.slice(3));
            } else {
                list.screenState.launcher = false;
                if (!SessionManager.exec(command))
                    Quickshell.execDetached(command);
            }
        }
    }
}
