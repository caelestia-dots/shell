import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import Caelestia.Config

IconImage {
    id: root

    property real saturation: GlobalConfig.appearance.appIcons.saturation

    asynchronous: true

    layer.enabled: saturation !== 0 || GlobalConfig.appearance.appIcons.contrast !== 0 || GlobalConfig.appearance.appIcons.brightness !== 0
    layer.effect: MultiEffect {
        saturation: root.saturation
        contrast: GlobalConfig.appearance.appIcons.contrast
        brightness: GlobalConfig.appearance.appIcons.brightness
    }
}
