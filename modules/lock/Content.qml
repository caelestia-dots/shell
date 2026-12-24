import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components

RowLayout {
    id: root

    required property var lock

    readonly property real centerScale: Math.min(1, (root.lock.screen?.height ?? 1440) / 1440)
    readonly property int centerWidth: Tokens.sizes.lock.centerWidth * centerScale
    readonly property real sideWidth: Math.max(0, (root.width - root.centerWidth - root.spacing * 2) / 2)

    spacing: Tokens.spacing.largeIncreased * 2

    ColumnLayout {
        Layout.preferredWidth: root.sideWidth
        Layout.minimumWidth: root.sideWidth
        Layout.maximumWidth: root.sideWidth
        Layout.fillWidth: false
        spacing: Tokens.spacing.medium

        WeatherInfo {
            Layout.fillWidth: true
            rootHeight: root.height
        }

        Fetch {
            Layout.fillWidth: true
            rootHeight: root.height
        }

        Media {
            Layout.fillWidth: true
            Layout.fillHeight: true
            lock: root.lock
        }
    }

    Center {
        lock: root.lock
    }

    ColumnLayout {
        Layout.preferredWidth: root.sideWidth
        Layout.minimumWidth: root.sideWidth
        Layout.maximumWidth: root.sideWidth
        Layout.fillWidth: false
        spacing: Tokens.spacing.medium

        Resources {
            Layout.fillWidth: true
        }

        StyledRect {
            Layout.fillWidth: true
            Layout.fillHeight: true

            bottomRightRadius: Tokens.rounding.extraLarge
            radius: Tokens.rounding.medium
            color: Colours.tPalette.surfaceContainer

            NotifDock {
                lock: root.lock
            }
        }
    }
}
