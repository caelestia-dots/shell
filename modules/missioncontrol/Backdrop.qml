pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Scheme
import qs.components.widgets

Item {
    id: root

    required property ShellScreen screen
    required property real progress

    readonly property Item blurredBackdrop: (wallpaperLoader.item as BlurredWallpaper)?.blurred ?? null

    anchors.fill: parent
    visible: progress > 0
    opacity: progress

    // Solid opaque backing prevents sharp real windows underneath from ever bleeding through
    Rectangle {
        anchors.fill: parent
        color: Colours.palette.surfaceContainer
    }

    Loader {
        id: wallpaperLoader

        anchors.fill: parent
        active: root.visible

        sourceComponent: BlurredWallpaper {
            anchors.fill: parent
            sourceWidth: root.screen.width
            sourceHeight: root.screen.height
            asynchronous: true
        }
    }

    // Fallback for video wallpapers or while image isn't ready
    Loader {
        anchors.fill: parent
        active: root.visible && !((wallpaperLoader.item as BlurredWallpaper)?.ready ?? false)

        sourceComponent: WallpaperImpl {
            anchors.fill: parent
            playing: false
        }
    }

    // Gentle dim so the scaled preview stage clones pop cleanly
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0.35
    }
}
