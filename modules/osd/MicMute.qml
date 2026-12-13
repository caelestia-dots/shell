pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.services

// Transient icon shown at the bottom-right corner whenever the mute state of
// the default microphone changes, regardless of what changed it (keybind,
// hardware mute key or another application).
//
// The panel background is drawn by ContentWindow's BlobRect, the same way the
// OSD and utilities panels are drawn, so it fuses into the shell border.
Item {
    id: root

    required property ShellScreen screen

    property bool shown
    property real offsetScale: shown ? 0 : 1

    // Horizontal shift applied by the parent (Panels.qml) when the sidebar is
    // open, so the panel stays clear of it.
    property real sidebarOffset: 0

    readonly property bool sourceMuted: Audio.sourceMuted

    // Match the OSD panel width exactly (its ColumnLayout is sliderWidth wide,
    // padded by padding.large and shifted by the border-thickness correction).
    implicitWidth: Tokens.sizes.osd.sliderWidth + Tokens.padding.large
        + CUtils.clamp(Tokens.padding.large - Config.border.thickness, 0, Tokens.padding.large)
    implicitHeight: Tokens.sizes.osd.sliderWidth + Tokens.padding.large * 2

    function show(): void {
        // There is one instance per screen; only the active monitor should
        // react to mute changes, and only when OSD feedback is enabled.
        if (!Config.osd.enabled || Hypr.monitorFor(root.screen) !== Hypr.focusedMonitor)
            return;
        shown = true;
        timer.restart();
    }

    // The parent (Panels.qml) anchors this to the bottom-right corner.
    // Slide down/right out of the corner when hidden.
    anchors.rightMargin: sidebarOffset + (-implicitWidth - 5) * offsetScale
    anchors.bottomMargin: (-implicitHeight - 5) * offsetScale

    visible: offsetScale < 1
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }

    Connections {
        function onSourceMutedChanged(): void {
            root.show();
        }

        target: Audio
    }

    Timer {
        id: timer

        interval: Config.osd.hideDelay
        onTriggered: root.shown = false
    }

    // Handle styled exactly like the FilledSlider handle used by the volume
    // and brightness sliders.
    Item {
        id: handle

        anchors.centerIn: parent
        implicitWidth: Tokens.sizes.osd.sliderWidth
        implicitHeight: Tokens.sizes.osd.sliderWidth

        Elevation {
            anchors.fill: handleRect
            radius: handleRect.radius
            level: 1
        }

        StyledRect {
            id: handleRect

            anchors.fill: parent

            radius: Tokens.rounding.full
            color: root.sourceMuted ? Colours.palette.m3error : Colours.palette.m3inverseSurface

            Behavior on color {
                CAnim {}
            }

            MaterialIcon {
                anchors.centerIn: parent
                // Same baseline correction as FilledSlider's icon.
                anchors.verticalCenterOffset: 1

                text: root.sourceMuted ? "mic_off" : "mic"
                color: root.sourceMuted ? Colours.palette.m3onError : Colours.palette.m3inverseOnSurface
                font: Tokens.font.icon.medium
            }
        }
    }
}
