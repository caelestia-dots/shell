import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import Caelestia.Config

IconImage {
    id: root

    property real saturation: GlobalConfig.appearance.appIcons.saturation

    asynchronous: true

    layer.enabled: true
    layer.effect: MultiEffect {
        saturation: root.saturation
        contrast: GlobalConfig.appearance.appIcons.contrast
        brightness: GlobalConfig.appearance.appIcons.brightness
    }
}
