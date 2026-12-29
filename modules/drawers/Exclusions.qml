pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components.containers
import qs.modules.bar as Bar

Scope {
    id: root

    required property ShellScreen screen
    required property Bar.BarWrapper bar
    property real topExtra: 0
    property real edgePad: 0

    ExclusionZone {
        anchors.left: true
        exclusiveZone: root.bar.exclusiveZone + root.edgePad
    }

    ExclusionZone {
        anchors.top: true
        exclusiveZone: contentItem.Config.border.thickness + root.topExtra + root.edgePad
    }

    ExclusionZone {
        anchors.right: true
        exclusiveZone: contentItem.Config.border.thickness + root.edgePad
    }

    ExclusionZone {
        anchors.bottom: true
        exclusiveZone: contentItem.Config.border.thickness + root.edgePad
    }

    component ExclusionZone: StyledWindow {
        screen: root.screen
        name: "border-exclusion"
        animType: StyledWindow.NoAnim
        exclusiveZone: contentItem.Config.border.thickness
        mask: Region {}
        implicitWidth: 1
        implicitHeight: 1
    }
}
