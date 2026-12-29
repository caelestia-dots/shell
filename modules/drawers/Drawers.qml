pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.services
import qs.modules.missioncontrol as MissionControl

Variants {
    model: Screens.screens

    Scope {
        id: scope

        required property ShellScreen modelData

        Exclusions {
            screen: scope.modelData
            bar: content.bar
        }

        Loader {
            id: mcSurfaceLoader

            active: content.panels.missionControl.stageProgress > 0

            sourceComponent: MissionControl.BackdropWindow {
                screen: scope.modelData
                screenState: content.screenState
                barWidth: content.bar.implicitWidth
                borderThickness: content.borderThickness
                stripHeight: content.panels.missionControl.implicitHeight
                progress: content.panels.missionControl.stageProgress
            }
        }

        ContentWindow {
            id: content

            screen: scope.modelData
            // qmllint disable incompatible-type missing-property
            mcStage: mcSurfaceLoader.item?.stage ?? null
            // qmllint enable incompatible-type missing-property
        }
    }
}
