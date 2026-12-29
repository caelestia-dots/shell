pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.State
import qs.components
import qs.components.containers
import qs.components.effects
import qs.services
import qs.modules.bar
import qs.modules.missioncontrol as MissionControl

StyledWindow {
    id: root

    readonly property alias bar: bar
    readonly property alias panels: panels
    readonly property alias interactionWrapper: interactions
    readonly property alias panelBlobs: blobs

    readonly property ScreenState screenState: ShellState.forScreen(screen)

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property HyprlandWorkspace specialWs: Hypr.specialWorkspaceFor(monitor)
    readonly property bool hasFullscreenOnNormalWs: Hypr.hasFullscreenWindowOnWs(monitor?.activeWorkspace)
    readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(monitor)

    property real fsTransitionProg: hasFullscreen ? 1 : 0
    readonly property real sdfBorderOffset: 2 * fsTransitionProg // SDFs joins are not exact, so offset by 2px to ensure nothing shows
    readonly property real borderThickness: contentItem.Config.border.thickness * (1 - fsTransitionProg)
    readonly property real roundingScale: (RuntimeState.gameMode && GlobalConfig.utilities.gameMode.options["decoration:rounding"] === 0 ? 0 : 1) * (1 - fsTransitionProg)
    readonly property real shadowOpacity: 0.7 * (1 - fsTransitionProg)
    readonly property real borderLayoutThickness: hasFullscreen ? 0 : contentItem.Config.border.thickness
    readonly property bool panelsAboveToplevels: !hasFullscreen || WlrLayershell.layer === WlrLayer.Overlay

    property color surfaceColour: Colours.tPalette.surface

    readonly property int dragMaskPadding: {
        if (focusGrab.active || panels.popouts.isDetached)
            return 0;

        if (specialWs || monitor?.activeWorkspace?.toplevels.values.length > 0)
            return 0;

        const thresholds = [];
        for (const panel of ["dashboard", "launcher", "session", "sidebar"])
            if (contentItem.Config[panel].enabled)
                thresholds.push(contentItem.Config[panel].dragThreshold);
        return Math.max(...thresholds);
    }

    onHasFullscreenChanged: {
        screenState.launcher = false;
        screenState.session = false;
        screenState.dashboard = false;
        panels.popouts.close();
        screenState.missionControl = false;
    }

    name: "drawers"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: (fsTransitionProg > 0 && contentItem.Config.general.showOverFullscreen) || (specialWs && hasFullscreenOnNormalWs) ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.keyboardFocus: screenState.launcher || screenState.session ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // A null mask takes input everywhere, so the stage grab handles work.
    // Holding Super restores `regions` so Hyprland's native Super+drag reaches live windows.
    mask: hasFullscreen ? emptyRegion : (screenState.missionControl && GlobalConfig.missionControl.enabled && !MissionControlState.superHeld) ? null : regions

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    Behavior on fsTransitionProg {
        Anim {}
    }

    Behavior on surfaceColour {
        CAnim {}
    }

    Region {
        id: emptyRegion

        x: panels.notifications.x + bar.implicitWidth
        y: panels.notifications.y + root.borderThickness
        width: panels.notifications.width
        height: panels.notifications.height

        Region {
            x: root.width - width
            y: panels.osdWrapper.y + root.borderThickness
            width: panels.osdWrapper.width * (1 - panels.osd.offsetScale) + root.borderThickness
            height: panels.osd.height
        }
    }

    Regions {
        id: regions

        bar: bar
        panels: panels
        win: root
    }

    HyprlandFocusGrab {
        id: focusGrab

        active: {
            const s = root.screenState;
            const conf = root.contentItem.Config;
            if (s.missionControl && !WindowDrag.active)
                return true;
            if ((s.launcher && conf.launcher.enabled) || (s.session && conf.session.enabled) || (s.sidebar && conf.sidebar.enabled))
                return true;
            if (!conf.dashboard.showOnHover && s.dashboard && conf.dashboard.enabled)
                return true;
            if (panels.popouts.currentName.startsWith("traymenu") && (panels.popouts.current as StackView)?.depth > 1)
                return true;
            return false;
        }
        windows: [root]
        onCleared: {
            root.screenState.launcher = false;
            root.screenState.session = false;
            root.screenState.sidebar = false;
            root.screenState.dashboard = false;
            root.screenState.missionControl = false;
            panels.popouts.hasCurrent = false;
            bar.closeTray();
        }
    }

    // Type to search: keys typed in Mission Control open the launcher with that text
    Item {
        id: typeCatcher

        Keys.onEscapePressed: event => {
            if (MissionDrag.dragActive && MissionDrag.dragSource !== "external") {
                MissionDrag.cancelInternalDrag();
                event.accepted = true;
                return;
            }
            event.accepted = root.screenState.missionControl;
            root.screenState.missionControl = false;
        }

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R) {
                MissionControlState.superHeld = root.screenState.missionControl;
                return;
            }
            if (!root.screenState.missionControl || !GlobalConfig.missionControl.typeToSearch || !Config.launcher.enabled)
                return;
            if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
                return;
            const c = event.text;
            if (c.length !== 1 || c.charCodeAt(0) < 32 || c.charCodeAt(0) === 127 || (!root.screenState.launcherQuery && !root.screenState.launcher && c === " "))
                return;
            root.screenState.launcher = true;
            root.screenState.launcherQuery += c;
            event.accepted = true;
        }

        Keys.onReleased: event => {
            if (event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R)
                MissionControlState.superHeld = false;
        }

        Connections {
            function onMissionControlChanged(): void {
                if (root.screenState.missionControl)
                    typeCatcher.forceActiveFocus();
                else
                    root.screenState.launcherQuery = "";
            }

            function onLauncherChanged(): void {
                if (!root.screenState.launcher) {
                    root.screenState.launcherQuery = "";
                    if (root.screenState.missionControl)
                        typeCatcher.forceActiveFocus();
                }
            }

            target: root.screenState
        }
    }

    Loader {
        active: GlobalConfig.missionControl.enabled
        sourceComponent: MissionControl.LiveCaptures {
            screen: root.screen
        }
    }

    StyledRect {
        anchors.fill: parent
        opacity: (root.screenState.session && Config.session.enabled) || panels.popouts.detachedMode !== "" ? 0.5 : 0
        color: "black"

        Behavior on opacity {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }

    Item {
        anchors.fill: parent
        opacity: root.surfaceColour.a
        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            blurMax: 15
            shadowColor: Qt.alpha("black", Math.max(0, root.shadowOpacity))
        }

        PanelBlobs {
            id: blobs

            anchors.fill: parent
            panels: panels
            bar: bar
            color: root.surfaceColour
            smoothing: root.contentItem.Config.border.smoothing
            deformScale: Config.appearance.deformScale
            borderThickness: root.borderThickness
            borderRounding: Config.border.rounding * root.roundingScale
            sdfBorderOffset: root.sdfBorderOffset
        }
    }

    Interactions {
        id: interactions

        screen: root.screen
        popouts: panels.popouts
        screenState: root.screenState
        panels: panels
        bar: bar
        borderThickness: root.borderLayoutThickness
        fullscreen: root.hasFullscreen

        MissionControl.StageInput {
            screen: root.screen
            screenState: root.screenState
            x: bar.implicitWidth
            y: root.borderThickness + panels.missionControl.implicitHeight
            width: Math.max(0, root.width - bar.implicitWidth - root.borderThickness)
            height: Math.max(0, root.height - root.borderThickness * 2 - panels.missionControl.implicitHeight)
            visible: root.screenState.missionControl && !MissionControlState.superHeld
        }

        Panels {
            id: panels

            screen: root.screen
            screenState: root.screenState
            bar: bar
            borderThickness: root.borderThickness
            fullscreen: root.hasFullscreen

            utilities.horizontalStretch: (blobs.sidebar.rawDeformMatrix.m11 - 1) / 2 + 1
            utilities.deformMatrix: blobs.utilities.rawDeformMatrix

            dashboard.transform: Matrix4x4 {
                matrix: blobs.dashboard.deformMatrix
            }
            missionControl.transform: Matrix4x4 {
                matrix: blobs.missionControl.deformMatrix
            }
            launcher.transform: Matrix4x4 {
                matrix: blobs.launcher.deformMatrix
            }
            session.transform: Matrix4x4 {
                matrix: blobs.session.deformMatrix
            }
            sidebar.transform: Matrix4x4 {
                matrix: blobs.sidebar.deformMatrix
            }
            osd.transform: Matrix4x4 {
                matrix: blobs.osd.deformMatrix
            }
            notifications.transform: Matrix4x4 {
                matrix: blobs.notifications.deformMatrix
            }
            utilities.transform: Matrix4x4 {
                matrix: blobs.utilities.deformMatrix
            }
            popouts.transform: Matrix4x4 {
                matrix: blobs.popouts.deformMatrix
            }
        }

        BarWrapper {
            id: bar

            anchors.top: parent.top
            anchors.bottom: parent.bottom

            screen: root.screen
            screenState: root.screenState
            popouts: panels.popouts

            fullscreen: root.hasFullscreen
        }
    }

    MissionControl.DragOverlay {
        screen: root.screen
        stripHeight: panels.missionControl.implicitHeight
        enabled: false
    }

    InvertedCorners {
        anchors.fill: parent
        radius: Config.border.screenRounding * root.roundingScale
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "rootWindow"
        component: root
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "interactionWrapper"
        component: interactions
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "bar"
        component: bar
    }

    ShellState.ComponentRef {
        screen: root.screen
        slot: "panels"
        component: panels
    }
}
