import QtQuick
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services

// Drop target offered while a window is being dragged over the strip
Rectangle {
    id: root

    property bool shown
    readonly property bool hovered: shown && !MissionDrag.droppedOnNew && MissionDrag.hoverWs === "new"

    // droppedOnNew zeroes dead-on (visible, not the opacity fade) in the
    // drop moment, before the created workspace takes this card's place
    visible: !MissionDrag.droppedOnNew && opacity > 0
    opacity: shown ? 1 : 0
    radius: Tokens.rounding.medium
    color: Qt.alpha(Colours.palette.primary, hovered ? 0.18 : 0.06)
    border.width: hovered ? 2 : 1
    border.color: hovered ? Colours.palette.primary : Colours.palette.outlineVariant

    Behavior on opacity {
        Anim {
            type: Anim.FastEffects
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        MaterialIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "add"
            color: Colours.palette.primary
        }

        StyledText {
            text: Tr.tr("New workspace")
            font: Tokens.font.label.small
            color: Colours.palette.onSurfaceVariant
        }
    }
}
