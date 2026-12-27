pragma ComponentBehavior: Bound

import QtQuick
import M3Shapes
import Caelestia
import Caelestia.Config
import Caelestia.Multimedia
import Caelestia.Scheme
import qs.components
import qs.components.effects
import qs.utils

Item {
    id: root

    required property int centerWidth
    readonly property color bgColour: Colours.tPalette.surfaceContainerHighest
    readonly property rect bounds: {
        // Force update when the shape, its height, or its progress changes
        CUtils.dependency(shape.height);
        CUtils.dependency(shape.shape);
        CUtils.dependency(shape.morphProgress);
        return shape.pathBounds();
    }

    implicitWidth: Math.round(centerWidth * 0.7)
    implicitHeight: bounds.height

    MaterialShape {
        id: shape

        anchors.centerIn: parent
        anchors.verticalCenterOffset: (height - root.bounds.height) / 2 - root.bounds.y
        implicitSize: root.implicitWidth

        shape: {
            if (Config.lock.pfpShape === MaterialShape.Custom) {
                console.warn(lc, `"Custom" cannot be used for pfpShape; falling back to "ClamShell"`);
                return MaterialShape.ClamShell;
            }

            return Config.lock.pfpShape;
        }
        color: Qt.alpha(root.bgColour, 1)
        opacity: root.bgColour.a
        layer.enabled: true
    }

    MaterialIcon {
        anchors.centerIn: parent

        text: "person"
        color: Colours.palette.onSurfaceVariant
        fontStyle: Tokens.font.icon.size(root.centerWidth / 4).build()
        visible: !pfp.ready
    }

    Visual {
        id: pfp

        anchors.fill: shape
        source: `${Paths.home}/.face`
        playing: true

        layer.enabled: true
        layer.effect: Mask {
            maskSource: shape
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.lock"
        defaultLogLevel: LoggingCategory.Info
    }
}
