pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.items
import qs.modules.launcher.services

StyledListView {
    id: root

    required property SearchBar search
    required property ScreenState screenState

    property string displayText
    property string displayMode
    property var displaySpec: null

    readonly property string requestedState: stateFor(search.text, screenState.launcherMode)
    readonly property string displayState: stateFor(displayText, displayMode)
    readonly property string pathMode: pathModeFor(displayText, displayMode)

    function syncDisplayText(): void {
        if (screenState.launcher && requestedState === displayState) {
            displaySpec = screenState.launcherSpec;
            displayMode = screenState.launcherMode;
            displayText = search.text;
        }
    }

    function pathModeFor(text: string, mode: string): string {
        if (mode === "edit" || mode === "term" || mode === "pick")
            return mode;

        const prefix = GlobalConfig.launcher.actionPrefix;
        if (text.startsWith(`${prefix}edit `))
            return "edit";
        if (text.startsWith(`${prefix}term `))
            return "term";

        return "";
    }

    function stateFor(text: string, mode: string): string {
        if (mode === "custom")
            return "custom";

        if (pathModeFor(text, mode) !== "")
            return "paths";

        const prefix = GlobalConfig.launcher.actionPrefix;
        if (text.startsWith(prefix)) {
            for (const action of ["calc", "scheme", "variant"])
                if (text.startsWith(`${prefix}${action} `))
                    return action;

            return "actions";
        }

        return "apps";
    }

    function resultsFor(text: string, mode: string, spec: var): var {
        switch (stateFor(text, mode)) {
        case "custom":
            return CustomPicker.query();
        case "paths":
            return PathPicker.query(text, pathModeFor(text, mode), spec);
        case "actions":
            return Actions.query(text);
        case "calc":
            return [0];
        case "scheme":
            return Schemes.query(text);
        case "variant":
            return M3Variants.query(text);
        default:
            return Apps.search(text);
        }
    }

    model: ScriptModel {
        values: root.resultsFor(root.displayText, root.displayMode, root.displaySpec)
        onValuesChanged: root.currentIndex = 0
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
        color: Colours.palette.m3onSurface
        opacity: 0.08

        y: root.currentItem?.y ?? 0
        implicitWidth: root.width
        implicitHeight: root.currentItem?.implicitHeight ?? 0

        Behavior on y {
            Anim {}
        }
    }

    state: screenState.launcher ? requestedState : displayState

    onStateChanged: {
        if (state === "scheme" || state === "variant")
            Schemes.reload();
        else if (state === "paths")
            PathPicker.reload(pathModeFor(search.text, screenState.launcherMode), screenState.launcherSpec);
        else if (state === "custom")
            CustomPicker.reload(screenState.launcherSpec);
    }

    Component.onCompleted: {
        displaySpec = screenState.launcherSpec;
        displayMode = screenState.launcherMode;
        displayText = search.text;
        if (state === "paths")
            PathPicker.reload(pathModeFor(search.text, screenState.launcherMode), screenState.launcherSpec);
        else if (state === "custom")
            CustomPicker.reload(screenState.launcherSpec);
    }

    states: [
        State {
            name: "apps"

            PropertyChanges {
                root.delegate: appItem
            }
        },
        State {
            name: "paths"

            PropertyChanges {
                root.delegate: pathItem
            }
        },
        State {
            name: "custom"

            PropertyChanges {
                root.delegate: customItem
            }
        },
        State {
            name: "actions"

            PropertyChanges {
                root.delegate: actionItem
            }
        },
        State {
            name: "calc"

            PropertyChanges {
                root.delegate: calcItem
            }
        },
        State {
            name: "scheme"

            PropertyChanges {
                root.delegate: schemeItem
            }
        },
        State {
            name: "variant"

            PropertyChanges {
                root.delegate: variantItem
            }
        }
    ]

    transitions: Transition {
        SequentialAnimation {
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 1
                    to: 0
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 1
                    to: 0.9
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
            }
            PropertyAction {
                target: root
                property: "delegate"
                value: null
            }
            ScriptAction {
                script: {
                    root.displaySpec = root.screenState.launcherSpec;
                    root.displayMode = root.screenState.launcherMode;
                    root.displayText = root.search.text;
                }
            }
            PropertyAction {
                target: root
                property: "delegate"
            }
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 0.9
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
            }
            PropertyAction {
                targets: [root.add, root.remove]
                property: "enabled"
                value: true
            }
        }
    }

    StyledScrollBar.vertical: StyledScrollBar {
        flickable: root
    }

    add: Transition {
        enabled: !root.state

        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            from: 0
            to: 1
        }
    }

    remove: Transition {
        enabled: !root.state

        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            from: 1
            to: 0
        }
    }

    move: Transition {
        Anim {
            property: "y"
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    addDisplaced: Transition {
        Anim {
            property: "y"
            type: Anim.StandardSmall
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    displaced: Transition {
        Anim {
            property: "y"
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    Component {
        id: appItem

        AppItem {
            screenState: root.screenState
        }
    }

    Component {
        id: actionItem

        ActionItem {
            list: root
        }
    }

    Component {
        id: calcItem

        CalcItem {
            list: root
        }
    }

    Component {
        id: schemeItem

        SchemeItem {
            list: root
        }
    }

    Component {
        id: pathItem

        PathItem {
            list: root
        }
    }

    Component {
        id: customItem

        CustomItem {
            list: root
        }
    }

    Component {
        id: variantItem

        VariantItem {
            list: root
        }
    }

    Connections {
        function onTextChanged() {
            root.syncDisplayText();
            if (root.requestedState === "paths")
                PathPicker.updateSearch(root.search.text, root.pathModeFor(root.search.text, root.screenState.launcherMode), root.screenState.launcherSpec);
            else if (root.requestedState === "custom")
                CustomPicker.updateSearch(root.search.text, root.screenState.launcherSpec);
        }

        target: root.search
    }

    Connections {
        function onLauncherChanged() {
            root.syncDisplayText();
            if (root.screenState.launcher && root.requestedState === "paths")
                PathPicker.reload(root.pathModeFor(root.search.text, root.screenState.launcherMode), root.screenState.launcherSpec);
            else if (root.screenState.launcher && root.requestedState === "custom")
                CustomPicker.reload(root.screenState.launcherSpec);
        }

        function onLauncherModeChanged() {
            root.syncDisplayText();
            if (root.screenState.launcher && root.requestedState === "paths")
                PathPicker.reload(root.pathModeFor(root.search.text, root.screenState.launcherMode), root.screenState.launcherSpec);
            else if (root.screenState.launcher && root.requestedState === "custom")
                CustomPicker.reload(root.screenState.launcherSpec);
        }

        function onLauncherSpecChanged() {
            root.syncDisplayText();
            if (root.screenState.launcher && root.requestedState === "paths")
                PathPicker.reload(root.pathModeFor(root.search.text, root.screenState.launcherMode), root.screenState.launcherSpec);
            else if (root.screenState.launcher && root.requestedState === "custom")
                CustomPicker.reload(root.screenState.launcherSpec);
        }

        target: root.screenState
    }
}
