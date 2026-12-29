pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services

Variants {
    model: Screens.screens

    Scope {
        id: scope

        required property ShellScreen modelData

        Exclusions {
            screen: scope.modelData
            bar: content.bar
            topExtra: content.screenState.missionControl ? content.panels.missionControl.implicitHeight : 0
            edgePad: content.screenState.missionControl ? MissionControlState.edgePad : 0
        }

        ContentWindow {
            id: content

            screen: scope.modelData
        }
    }
}
