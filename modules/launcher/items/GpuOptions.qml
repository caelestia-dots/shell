pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property DesktopEntry entry
    required property bool expanded

    readonly property string selectedId: Apps.gpuFor(root.entry.id)
    readonly property string currentId: Apps.currentGpuId(root.entry.id)

    implicitHeight: root.expanded ? Apps.gpuPanelHeight : 0
    opacity: root.expanded ? 1 : 0
    visible: opacity > 0

    Behavior on implicitHeight {
        Anim {
            type: Anim.Emphasized
        }
    }

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.small
        spacing: 0

        Repeater {
            model: root.expanded ? Gpu.devices : []

            delegate: StyledRect {
                id: deviceItem

                required property var modelData

                readonly property bool selected: deviceItem.modelData.id === root.currentId
                readonly property string formLabel: deviceItem.modelData.formFactor === "integrated" ? "iGPU" : (deviceItem.modelData.formFactor === "discrete" ? "dGPU" : "GPU")
                readonly property string wordmark: deviceItem.modelData.vendor === "nvidia" ? "NVIDIA" : (deviceItem.modelData.vendor === "amd" ? (/radeon|rx/i.test(deviceItem.modelData.rawName) ? "RADEON" : "AMD") : (deviceItem.modelData.vendor === "intel" ? (deviceItem.modelData.formFactor === "discrete" && /arc/i.test(deviceItem.modelData.rawName) ? "ARC" : "intel") : deviceItem.modelData.name))
                readonly property string iconSource: Apps.gpuIconSource(deviceItem.modelData.formFactor)

                Layout.fillWidth: true
                Layout.preferredHeight: Apps.gpuOptionRowHeight
                radius: Tokens.rounding.small
                color: Qt.alpha(Colours.palette.m3onSecondaryContainer, selected ? 0.12 : 0)

                StateLayer {
                    onClicked: {
                        Apps.setGpuFor(root.entry.id, deviceItem.modelData.id);
                        Apps.closeGpuMenu();
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    spacing: Tokens.spacing.medium

                    IconImage {
                        source: deviceItem.iconSource
                        implicitSize: Math.round(Tokens.font.icon.large.pointSize * 1.8)
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: deviceItem.wordmark
                            color: Colours.palette.m3onSecondaryContainer
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: `${deviceItem.modelData.name} · ${deviceItem.formLabel} · ${deviceItem.modelData.id}`
                            color: Qt.alpha(Colours.palette.m3onSecondaryContainer, 0.7)
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                        }
                    }

                    MaterialIcon {
                        visible: deviceItem.selected
                        text: "check"
                        color: Colours.palette.m3onSecondaryContainer
                        fontStyle: Tokens.font.icon.small
                    }
                }
            }
        }
    }
}
