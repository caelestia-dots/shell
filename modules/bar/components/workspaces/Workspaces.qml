pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Caelestia
import Caelestia.Components
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

ClipRect {
    id: root

    required property ShellScreen screen
    required property bool fullscreen
    required property ScreenState screenState

    readonly property real arrowSize: Tokens.sizes.bar.innerWidth - Tokens.padding.small
    readonly property real arrowSpace: GlobalConfig.missionControl.enabled ? arrowSize + Tokens.spacing.extraSmall : 0

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property bool onSpecial: !!Hypr.specialWorkspaceFor(monitor)
    readonly property string activeWsAddress: monitor?.activeWorkspace?.address ?? ""
    readonly property int activeWsIdx: activeWsAddress ? workspaceIndex(activeWsAddress) : -1
    readonly property int shown: Math.max(1, Config.bar.workspaces.shown)

    readonly property var allAddresses: WorkspaceGroups.displayedWorkspaces(root.monitor)
    readonly property var wsAddresses: {
        const start = Math.floor(Math.max(0, allAddresses.indexOf(activeWsAddress)) / shown) * shown;
        return allAddresses.slice(start, start + shown);
    }

    readonly property var workspaces: {
        CUtils.dependency(workspaces.itemsDirty);
        return wsAddresses.map(ws => workspaces.itemAtIndex(workspaceIndex(ws)));
    }

    property real blur: onSpecial ? 1 : 0

    function workspaceIndex(ws: string): int {
        return wsAddresses.indexOf(ws);
    }

    implicitWidth: Tokens.sizes.bar.innerWidth
    implicitHeight: workspaces.layoutHeight + workspaces.anchors.margins * 2 + arrowSpace

    color: Colours.tPalette.surfaceContainer
    radius: Tokens.rounding.full

    onVisibleChanged: {
        if (!visible)
            MissionDrag.updatePillHover(root.screen, root.screenState, false);
    }

    onFullscreenChanged: {
        if (fullscreen)
            MissionDrag.updatePillHover(root.screen, root.screenState, false);
    }

    Item {
        anchors.fill: parent
        scale: root.onSpecial ? 0.8 : 1
        opacity: root.onSpecial ? 0.5 : 1
        visible: !root.fullscreen

        layer.enabled: root.blur > 0
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: root.blur
            blurMax: 32
        }

        Loader {
            asynchronous: true
            opacity: Config.bar.workspaces.occupiedBg ? 1 : 0
            active: opacity > 0

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall

            sourceComponent: OccupiedBg {
                workspaces: root.workspaces
                wsSpacing: workspaces.spacing
            }

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        LazyListView {
            id: workspaces

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.extraSmall
            implicitHeight: contentHeight

            spacing: Tokens.spacing.extraSmall
            removeDuration: Tokens.anim.durations.expressiveDefaultEffects

            model: ScriptModel {
                values: root.wsAddresses
            }

            delegate: Workspace {
                activeWsAddress: root.activeWsAddress
                ws: modelData
                monitor: root.monitor
                ordinal: WorkspaceGroups.ordinalFor(String(modelData))

                displayType: Config.bar.workspaces.displayType
                showWindows: Config.bar.workspaces.showWindows
                iconRules: GlobalConfig.bar.workspaces.workspaceIcons
                activeLabel: Config.bar.workspaces.activeLabel
                occupiedLabel: Config.bar.workspaces.occupiedLabel
                label: Config.bar.workspaces.label
            }
        }

        Loader {
            asynchronous: true
            opacity: Config.bar.workspaces.showUnoccupied ? 0 : 1
            active: opacity > 0

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall

            sourceComponent: GapMarkers {
                workspaces: root.workspaces
                wsSpacing: workspaces.spacing
            }

            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
        }

        Loader {
            asynchronous: true
            anchors.left: workspaces.left
            anchors.right: workspaces.right
            active: Config.bar.workspaces.activeIndicator

            sourceComponent: ActiveIndicator {
                activeWs: {
                    CUtils.dependency(workspaces.itemsDirty);
                    return workspaces.itemAtIndex(root.activeWsIdx) as Workspace;
                }
                mask: workspaces
            }
        }

        MouseArea {
            anchors.fill: workspaces
            onClicked: event => {
                const ws = (workspaces.itemAt(event.x, event.y) as Workspace)?.ws;
                if (!ws)
                    return;
                if (Hypr.focusedWorkspace?.address !== ws)
                    Hypr.focusWorkspace(ws);
                else
                    Hypr.toggleSpecial("special");
            }
        }

        Behavior on scale {
            Anim {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Loader {
        id: specialWs

        anchors.fill: parent

        asynchronous: true
        active: opacity > 0
        opacity: root.onSpecial ? 1 : 0

        sourceComponent: Item {
            StyledRect {
                anchors.fill: parent
                radius: Tokens.rounding.full
                color: Qt.alpha("black", Colours.mode === ColoursImpl.Light ? 0 : 0.2)
            }

            SpecialWorkspaces {
                anchors.fill: parent
                anchors.margins: Tokens.padding.extraSmall
                monitor: root.monitor

                scale: 0.5
                Component.onCompleted: scale = Qt.binding(() => root.onSpecial ? 1 : 0.5)

                Behavior on scale {
                    Anim {}
                }
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Behavior on blur {
        Anim {
            type: Anim.StandardSmall
        }
    }

    Behavior on implicitHeight {
        Anim {}
    }

    Item {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Tokens.padding.extraSmall
        anchors.horizontalCenter: parent.horizontalCenter

        visible: GlobalConfig.missionControl.enabled && !root.fullscreen
        implicitWidth: root.arrowSize
        implicitHeight: root.arrowSize

        StateLayer {
            radius: Tokens.rounding.full
            onClicked: root.screenState.missionControl = !root.screenState.missionControl
        }

        MaterialIcon {
            anchors.centerIn: parent
            text: "chevron_right"
            color: Colours.palette.onSurface
            rotation: root.screenState.missionControl ? 180 : 0

            Behavior on rotation {
                Anim {}
            }
        }
    }

    Connections {
        function onMoved(): void {
            if (!root.visible || root.fullscreen) {
                MissionDrag.updatePillHover(root.screen, root.screenState, false);
                return;
            }
            const p = root.mapFromItem(null, WindowDrag.x - root.screen.x, WindowDrag.y - root.screen.y);
            MissionDrag.updatePillHover(root.screen, root.screenState, root.contains(p));
        }

        target: WindowDrag
    }
}
