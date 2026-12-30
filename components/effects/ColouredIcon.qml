pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Multimedia
import qs.components

StyledImage {
    id: root

    required property color colour

    type: StyledImage.Icon
    layer.enabled: true
    layer.effect: Colouriser {
        sourceColor: analyser.dominantColour
        colorizationColor: root.colour

        VisualAnalyser {
            id: analyser

            source: root.loadedSource
        }
    }
}
