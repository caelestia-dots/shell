import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Blobs
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property DesktopEntry entry

    readonly property bool expanded: !!root.entry && Apps.expandedGpuMenuId === root.entry.id
    readonly property var currentDevice: root.entry ? (Gpu.devices.find(device => device.id === Apps.currentGpuId(root.entry.id)) ?? null) : null
    readonly property string iconSource: root.currentDevice ? Apps.gpuIconSource(root.currentDevice.formFactor) : ""

    implicitWidth: 32
    implicitHeight: 32

    BlobGroup {
        id: blobGroup

        color: button.containsMouse || button.pressed || root.expanded ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerHighest
        smoothing: root.Tokens.rounding.medium
        cornerFill: false

        Behavior on color {
            CAnim {}
        }
    }

    BlobRect {
        group: blobGroup
        anchors.fill: parent
        anchors.margins: (!button.pressed && button.containsMouse ? -root.Tokens.padding.extraSmall : 0) + (root.expanded ? -root.Tokens.padding.extraSmall : 0)
        radius: root.expanded ? root.Tokens.rounding.large : root.Tokens.rounding.medium

        Behavior on anchors.margins {
            Anim {}
        }

        Behavior on radius {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    MouseArea {
        id: button

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            if (root.entry)
                Apps.toggleGpuMenu(root.entry.id);
        }

        IconImage {
            anchors.centerIn: parent
            source: root.iconSource
            implicitSize: 20
        }
    }
}
