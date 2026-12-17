pragma ComponentBehavior: Bound

import QtQuick
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property ScreenState screenState
    required property var panels
    required property real maxHeight

    readonly property int padding: Tokens.padding.large
    readonly property int rounding: Tokens.rounding.extraLarge
    readonly property bool isCustomMode: screenState.launcherMode === "custom"
    readonly property string pathMode: {
        if (screenState.launcherMode === "edit" || screenState.launcherMode === "term" || screenState.launcherMode === "pick")
            return screenState.launcherMode;
        const prefix = GlobalConfig.launcher.actionPrefix;
        if (search.text.startsWith(`${prefix}edit `))
            return "edit";
        if (search.text.startsWith(`${prefix}term `))
            return "term";
        return "";
    }

    function acceptCurrent(alternate: bool): void {
        const currentItem = list.currentList?.currentItem;
        if (root.isCustomMode) {
            if (currentItem) {
                CustomPicker.accept(currentItem.modelData, root.screenState.launcherSpec, alternate);
                root.screenState.launcher = false;
            }
            return;
        }

        if (root.pathMode !== "") {
            if (currentItem) {
                PathPicker.open(currentItem.modelData, root.pathMode, root.screenState.launcherSpec, alternate);
                root.screenState.launcher = false;
            } else if (PathPicker.openLiteral(search.text, root.pathMode, root.screenState.launcherSpec, alternate)) {
                root.screenState.launcher = false;
            }
            return;
        }

        if (currentItem) {
            if (list.showWallpapers) {
                if (Colours.scheme === "dynamic" && currentItem.modelData.path !== Wallpapers.actualCurrent)
                    Wallpapers.previewColourLock = true;
                Wallpapers.setWallpaper(currentItem.modelData.path);
                root.screenState.launcher = false;
            } else if (search.text.startsWith(GlobalConfig.launcher.actionPrefix)) {
                if (search.text.startsWith(`${GlobalConfig.launcher.actionPrefix}calc `))
                    currentItem.onClicked();
                else
                    currentItem.modelData.onClicked(list.currentList);
            } else {
                Apps.launch(currentItem.modelData);
                root.screenState.launcher = false;
            }
        }
    }

    implicitWidth: listWrapper.width + padding * 2
    implicitHeight: search.height + listWrapper.height + padding + search.anchors.bottomMargin

    Item {
        id: listWrapper

        implicitWidth: list.width
        implicitHeight: list.height + root.padding

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: search.top
        anchors.bottomMargin: root.padding

        ContentList {
            id: list

            content: root
            screenState: root.screenState
            panels: root.panels
            maxHeight: root.maxHeight - search.implicitHeight - root.padding * 3
            search: search
            padding: root.padding
            rounding: root.rounding
        }
    }

    SearchBar {
        id: search

        objectName: "launcherSearch"

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.padding
        anchors.bottomMargin: CUtils.clamp(root.padding - Config.border.thickness, 0, root.padding)

        topPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)
        bottomPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)

        searchIcon.text: {
            if (root.isCustomMode || root.pathMode === "pick")
                return root.screenState.launcherSpec?.icon || "manage_search";
            if (root.pathMode === "edit")
                return "code";
            if (root.pathMode === "term")
                return "terminal";
            return "search";
        }
        placeholderText: {
            if (root.isCustomMode || root.pathMode === "pick")
                return root.screenState.launcherSpec?.placeholder || Tr.tr("Search...");
            if (root.pathMode === "edit")
                return Tr.tr("Open dir or file in editor (Shift+Enter: terminal)");
            if (root.pathMode === "term")
                return Tr.tr("Open terminal in directory (Shift+Enter: editor)");
            return Tr.tr("Type \"%1\" for commands").arg(GlobalConfig.launcher.actionPrefix);
        }

        onAccepted: root.acceptCurrent(false)

        Keys.onUpPressed: list.currentList?.decrementCurrentIndex()
        Keys.onDownPressed: list.currentList?.incrementCurrentIndex()

        Keys.onEscapePressed: root.screenState.launcher = false

        Keys.onPressed: event => {
            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ShiftModifier)) {
                if (root.pathMode !== "" || root.isCustomMode) {
                    root.acceptCurrent(true);
                    event.accepted = true;
                    return;
                }
            }

            if (!GlobalConfig.launcher.vimKeybinds)
                return;

            if (event.modifiers & Qt.ControlModifier) {
                if (event.key === Qt.Key_J || event.key === Qt.Key_N) {
                    list.currentList?.incrementCurrentIndex();
                    event.accepted = true;
                } else if (event.key === Qt.Key_K || event.key === Qt.Key_P) {
                    list.currentList?.decrementCurrentIndex();
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_Tab) {
                list.currentList?.incrementCurrentIndex();
                event.accepted = true;
            } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                list.currentList?.decrementCurrentIndex();
                event.accepted = true;
            }
        }

        Component.onCompleted: forceActiveFocus()

        Connections {
            function onLauncherChanged(): void {
                if (!root.screenState.launcher)
                    search.text = "";
            }

            function onLauncherModeChanged(): void {
                search.text = "";
                if (root.screenState.launcher)
                    search.forceActiveFocus();
            }

            function onLauncherSpecChanged(): void {
                search.text = "";
                if (root.screenState.launcher)
                    search.forceActiveFocus();
            }

            function onSessionChanged(): void {
                if (!root.screenState.session)
                    search.forceActiveFocus();
            }

            target: root.screenState
        }
    }
}
