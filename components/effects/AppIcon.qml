import QtQuick
import QtQuick.Effects
import Quickshell.Widgets

IconImage {
    id: root

    property real saturation: -0.35

    asynchronous: true

    layer.enabled: true
    layer.effect: MultiEffect {
        saturation: root.saturation
    }
}
