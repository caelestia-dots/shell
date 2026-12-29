pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.components
import qs.components.containers

// MC wallpaper and stage on a surface under the drawers, so the compositor blurs both behind
// the shell panels. Draws nothing outside MC and never takes input (StageInput does that). Always mapped: mapping on open would stack it on top
StyledWindow {
    id: root

    required property ScreenState screenState
    required property real progress
    required property real barWidth
    required property real borderThickness
    required property real stripHeight

    readonly property alias stage: stage

    name: "mc-backdrop"
    color: "transparent"
    WlrLayershell.exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    anchors.top: true
    anchors.bottom: true
    anchors.left: true
    anchors.right: true

    Loader {
        active: root.progress > 0
        sourceComponent: LiveCaptures {
            screen: root.screen
            pool: "stage"
        }
    }

    Backdrop {
        id: backdrop

        screen: root.screen
        progress: root.progress
    }

    Stage {
        id: stage

        screen: root.screen
        screenState: root.screenState
        progress: root.progress
        blurred: backdrop.blurredBackdrop
        x: root.barWidth
        y: root.borderThickness + root.stripHeight
        width: Math.max(0, root.width - root.barWidth - root.borderThickness)
        height: Math.max(0, root.height - root.borderThickness * 2 - root.stripHeight)
    }
}
