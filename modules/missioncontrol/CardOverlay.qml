pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

Item {
    id: root

    required property var hostCard

    visible: hostCard !== null
    x: hostCard ? hostCard.x : 0
    y: hostCard ? hostCard.y : 0
    width: hostCard ? hostCard.areaWidth : 0
    height: hostCard ? hostCard.areaHeight : 0

    // Soft hover tint on a drop target / shift-reorder target
    Rectangle {
        anchors.fill: parent
        radius: Tokens.rounding.medium
        color: Qt.alpha(Colours.palette.tertiary, 0.12)
        visible: opacity > 0
        opacity: (root.hostCard && (root.hostCard.isDropHovered || root.hostCard.isReorderTarget)) ? 1 : 0

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }
    }

    // Translucent 6-dot grip pill overlay on occupied cards while Shift is held
    Rectangle {
        anchors.fill: parent
        radius: Tokens.rounding.medium
        color: Qt.alpha(Colours.palette.surfaceContainerHighest, 0.16)
        opacity: root.hostCard && (MissionControlState.shiftHeld || root.hostCard.isReorderSource) && root.hostCard.isOccupied ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            Anim {
                duration: Math.max(100, Math.min(120, Tokens.anim.durations.small))
            }
        }

        Rectangle {
            anchors.centerIn: parent
            width: gripGrid.implicitWidth + Tokens.padding.medium * 2
            height: gripGrid.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.full
            color: Qt.alpha(Colours.palette.surfaceContainerHighest, 0.85)
            border.width: 1
            border.color: Qt.alpha(Colours.palette.outlineVariant, 0.8)

            Grid {
                id: gripGrid

                anchors.centerIn: parent
                columns: 3
                rows: 2
                columnSpacing: Tokens.spacing.extraSmall
                rowSpacing: Tokens.spacing.extraSmall

                Repeater {
                    model: 6

                    Rectangle {
                        readonly property real dotSize: Math.max(3, Math.round(Tokens.padding.extraSmall * 0.7))

                        width: dotSize
                        height: dotSize
                        radius: width / 2
                        color: Colours.palette.onSurface
                    }
                }
            }
        }
    }

    // Card border outline: active, placeholder, window-drop target, or shift-reorder state
    Rectangle {
        anchors.fill: parent
        color: "transparent"
        radius: Tokens.rounding.medium
        border.width: {
            if (!root.hostCard)
                return 0;
            if (root.hostCard.isDropHovered || root.hostCard.isReorderTarget)
                return Math.max(2, Math.round(Tokens.padding.extraSmall / 2));
            if (root.hostCard.isActive)
                return Math.max(1, Math.round(Tokens.padding.extraSmall / 2));
            if (MissionControlState.shiftHeld && root.hostCard.isOccupied)
                return 1;
            return 0;
        }
        border.color: {
            if (!root.hostCard)
                return "transparent";
            if (root.hostCard.isDropHovered || root.hostCard.isReorderTarget)
                return Colours.palette.tertiary;
            if (root.hostCard.isActive)
                return Colours.palette.primary;
            if (MissionControlState.shiftHeld && root.hostCard.isOccupied)
                return Qt.alpha(Colours.palette.primary, 0.7);
            return "transparent";
        }

        Behavior on border.color {
            CAnim {
                duration: Math.max(100, Math.min(120, Tokens.anim.durations.small))
            }
        }
    }
}
