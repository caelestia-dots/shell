pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property var modelData
    required property var list

    implicitHeight: Tokens.sizes.launcher.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: {
            CustomPicker.accept(root.modelData, root.list.displaySpec, false);
            root.list.screenState.launcher = false;
        }
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.margins: Tokens.padding.small

        MaterialIcon {
            id: icon

            anchors.verticalCenter: parent.verticalCenter
            text: root.modelData?.icon ?? "chevron_right"
            color: Colours.palette.primary
            fontStyle: Tokens.font.icon.builders.large.scale(1.25).build()
        }

        Column {
            anchors.left: icon.right
            anchors.leftMargin: Tokens.spacing.medium
            anchors.verticalCenter: parent.verticalCenter

            width: parent.width - icon.width - anchors.leftMargin - (badge.active ? badge.width + Tokens.spacing.small : 0)
            spacing: 0

            StyledText {
                text: root.modelData?.title ?? ""
                font: Tokens.font.body.medium

                elide: Text.ElideRight
                anchors.left: parent.left
                anchors.right: parent.right
            }

            StyledText {
                visible: Boolean(root.modelData?.subtitle)
                text: root.modelData?.subtitle ?? ""
                font: Tokens.font.body.small
                color: Colours.palette.outline

                elide: Text.ElideRight
                anchors.left: parent.left
                anchors.right: parent.right
            }
        }

        Loader {
            id: badge

            asynchronous: true
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            active: Boolean(root.modelData?.badge)

            sourceComponent: MaterialIcon {
                text: root.modelData?.badge ?? ""
                color: Colours.palette.outline
                fontStyle: Tokens.font.icon.medium
            }
        }
    }
}
