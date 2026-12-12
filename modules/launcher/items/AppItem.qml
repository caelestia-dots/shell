pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services
import qs.utils
import qs.modules.launcher.services

Item {
    id: root

    required property DesktopEntry modelData
    required property ScreenState screenState

    readonly property bool gpuExpanded: !!root.modelData && Apps.expandedGpuMenuId === root.modelData.id

    implicitHeight: Tokens.sizes.launcher.itemHeight + gpuOptions.implicitHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    StyledRect {
        anchors.fill: parent
        radius: Tokens.rounding.large
        color: root.gpuExpanded ? Colours.palette.m3secondaryContainer : Qt.alpha(Colours.palette.m3secondaryContainer, 0)
    }

    StateLayer {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: undefined
        height: Tokens.sizes.launcher.itemHeight
        radius: Tokens.rounding.large
        color: root.gpuExpanded ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
        onClicked: {
            Apps.launch(root.modelData);
            root.screenState.launcher = false;
        }
    }

    Item {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.topMargin: Tokens.padding.small
        height: Tokens.sizes.launcher.itemHeight - Tokens.padding.small * 2

        IconImage {
            id: icon

            asynchronous: true
            source: Quickshell.iconPath(root.modelData?.icon, "image-missing")
            implicitSize: parent.height * 0.8

            anchors.verticalCenter: parent.verticalCenter
        }

        Item {
            anchors.left: icon.right
            anchors.leftMargin: Tokens.spacing.medium
            anchors.verticalCenter: icon.verticalCenter

            implicitWidth: parent.width - icon.width - trailingControls.width - Tokens.spacing.medium * 2
            implicitHeight: name.implicitHeight + comment.implicitHeight

            StyledText {
                id: name

                text: root.modelData?.name ?? ""
                color: root.gpuExpanded ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                font: Tokens.font.body.medium
            }

            StyledText {
                id: comment

                text: (root.modelData?.comment || root.modelData?.genericName || root.modelData?.name) ?? ""
                font: Tokens.font.body.small
                color: root.gpuExpanded ? Qt.alpha(Colours.palette.m3onSecondaryContainer, 0.7) : Colours.palette.m3outline

                elide: Text.ElideRight
                width: parent.width

                anchors.top: name.bottom
            }
        }

        Row {
            id: trailingControls

            spacing: Tokens.spacing.extraSmall
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right

            Loader {
                active: Gpu.hasMultipleDevices
                sourceComponent: GpuButton {
                    entry: root.modelData
                }
            }

            Loader {
                asynchronous: true
                active: root.modelData && Strings.testRegexList(GlobalConfig.launcher.favouriteApps, root.modelData.id)

                sourceComponent: MaterialIcon {
                    text: "favorite"
                    fill: 1
                    color: root.gpuExpanded ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3primary
                }
            }
        }
    }

    Loader {
        id: gpuOptions

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: Tokens.sizes.launcher.itemHeight
        active: Gpu.hasMultipleDevices

        sourceComponent: GpuOptions {
            entry: root.modelData
            expanded: Apps.expandedGpuMenuId === root.modelData.id
        }
    }
}
