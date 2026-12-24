pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.controls
import qs.modules.launcher.items
import qs.modules.launcher.services

StyledListView {
    id: root

    required property ScreenState screenState

    readonly property LauncherNavigation navigation: screenState.navigation

    function enterRow(row: var): void {
        MenuService.enter(row, root.screenState);
    }

    function pickable(row: var): bool {
        return !!row && row.type !== "separator" && !row.disabled;
    }

    function moveSelection(dir: int): void {
        const vals = menuModel.values ?? [];
        let i = root.currentIndex + dir;
        while (i >= 0 && i < vals.length && !root.pickable(vals[i]))
            i += dir;
        if (i >= 0 && i < vals.length)
            root.currentIndex = i;
    }

    function settle(): void {
        const vals = menuModel.values ?? [];
        for (let i = 0; i < vals.length; i++) {
            if (root.pickable(vals[i])) {
                root.currentIndex = i;
                return;
            }
        }
        root.currentIndex = -1;
    }

    model: ScriptModel {
        id: menuModel

        values: MenuService.rowsFor(root.navigation.menuQuery, root.navigation.route)
        onValuesChanged: root.settle()
    }

    spacing: Tokens.spacing.small
    orientation: Qt.Vertical
    implicitHeight: (Tokens.sizes.launcher.itemHeight + spacing) * Math.min(Config.launcher.maxShown, count) - spacing

    preferredHighlightBegin: 0
    preferredHighlightEnd: height
    highlightRangeMode: ListView.ApplyRange

    highlightFollowsCurrentItem: false
    highlight: StyledRect {
        radius: Tokens.rounding.large
        color: Colours.palette.onSurface
        opacity: 0.08

        y: root.currentItem?.y ?? 0
        implicitWidth: root.width
        implicitHeight: root.currentItem?.implicitHeight ?? 0

        Behavior on y {
            Anim {}
        }
    }

    delegate: MenuItem {
        list: root
    }

    Component.onCompleted: if (root.screenState.launcher)
        MenuService.evalConds()

    StyledScrollBar.vertical: StyledScrollBar {
        flickable: root
    }

    Connections {
        function onLauncherChanged(): void {
            if (root.screenState.launcher)
                MenuService.evalConds();
        }

        target: root.screenState
    }

    Connections {
        function onRouteChanged(): void {
            root.positionViewAtBeginning();
        }

        target: root.navigation
    }
}
