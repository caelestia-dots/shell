pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState

    readonly property bool shouldBeActive: screenState.missionControl && GlobalConfig.missionControl.enabled
    property real offsetScale: shouldBeActive ? 0 : 1
    property real stageProgress: shouldBeActive ? 1 : 0
    readonly property int stageDuration: Math.max(150, Math.min(200, Tokens.anim.durations.normal))

    visible: offsetScale < 1
    clip: true
    implicitHeight: Math.round(screen.height * 0.2)
    anchors.topMargin: (-implicitHeight - 5) * offsetScale
    opacity: 1 - offsetScale

    onShouldBeActiveChanged: {
        if (shouldBeActive) {
            screenState.dashboard = false;
            screenState.launcher = false;
        }
    }

    Behavior on stageProgress {
        NumberAnimation {
            duration: root.stageDuration
            easing.type: Easing.OutCubic
        }
    }

    Behavior on offsetScale {
        Anim {}
    }

    Connections {
        function onDashboardChanged(): void {
            if (root.screenState.dashboard)
                root.screenState.missionControl = false;
        }

        function onLauncherChanged(): void {
            if (root.screenState.launcher && !GlobalConfig.missionControl.typeToSearch)
                root.screenState.missionControl = false;
        }

        target: root.screenState
    }

    // Preloaded outside the strip Loader so the downsampled wallpaper is
    // already decoded when Mission Control opens (no pop-in); cards sample
    // it via ShaderEffectSource. Sized from implicitHeight (stable) rather
    // than the flickable height (transient while Content is created).
    Image {
        id: preloadedWallpaper

        opacity: 0
        height: Math.max(1, root.implicitHeight)
        width: height * root.screen.width / Math.max(1, root.screen.height)
        source: MissionControlState.wallpaperIsVideo ? "" : MissionControlState.wallpaperUrl
        sourceSize.height: Math.ceil(height)
        fillMode: Image.PreserveAspectCrop
        cache: true
        asynchronous: true
    }

    Loader {
        id: stripLoader

        anchors.fill: parent
        active: root.shouldBeActive || root.visible
        opacity: root.shouldBeActive ? 1 : 0

        sourceComponent: Content {
            screen: root.screen
            screenState: root.screenState
            sharedWallpaper: preloadedWallpaper
        }

        Behavior on opacity {
            NumberAnimation {
                duration: Math.max(180, Tokens.anim.durations.normal)
                easing.type: Easing.OutCubic
            }
        }
    }
}
