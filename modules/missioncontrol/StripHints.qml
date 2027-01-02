import QtQuick
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services

Item {
    id: root

    visible: GlobalConfig.missionControl.showHints
    implicitHeight: visible ? hintRow.implicitHeight : 0 // the cards take the space

    Row {
        id: hintRow

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        KeyChip {
            key: "Shift"
            held: MissionControlState.shiftHeld
        }

        HintText {
            text: Tr.tr("+ drag to reorder within one monitor")
            opacity: MissionControlState.shiftHeld ? 0.95 : 0.7
        }

        HintText {
            text: "·"
        }

        KeyChip {
            key: "Super"
            held: MissionControlState.closeComboHeld
        }

        HintText {
            text: "+"
        }

        KeyChip {
            key: "Backspace"
            held: MissionControlState.closeComboHeld
        }

        HintText {
            text: Tr.tr("to close the current workspace")
        }

        HintText {
            text: Tr.tr("·  3-finger swipe right for new")
        }
    }

    component KeyChip: Rectangle {
        id: chip

        property string key
        property bool held: false
        readonly property int fadeDuration: Math.max(100, Math.min(120, Tokens.anim.durations.small))

        anchors.verticalCenter: parent.verticalCenter
        width: chipLabel.implicitWidth + Tokens.padding.small * 2
        height: chipLabel.implicitHeight + Math.max(2, Math.round(Tokens.padding.extraSmall / 2))
        radius: Tokens.rounding.small
        color: held ? Qt.alpha(Colours.palette.primary, 0.18) : "transparent"
        border.width: 1
        border.color: held ? Colours.palette.primary : Colours.palette.outlineVariant

        Behavior on color {
            CAnim {
                duration: chip.fadeDuration
            }
        }

        Behavior on border.color {
            CAnim {
                duration: chip.fadeDuration
            }
        }

        StyledText {
            id: chipLabel

            anchors.centerIn: parent
            text: chip.key
            font: Tokens.font.label.small
            color: chip.held ? Colours.palette.primary : Colours.palette.onSurfaceVariant

            Behavior on color {
                CAnim {
                    duration: chip.fadeDuration
                }
            }
        }
    }

    component HintText: StyledText {
        anchors.verticalCenter: parent.verticalCenter
        font: Tokens.font.label.small
        color: Colours.palette.onSurfaceVariant
        opacity: 0.7
    }
}
