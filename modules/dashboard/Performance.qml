import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.Services
import qs.components
import qs.modules.dashboard.performance

Item {
    id: root

    implicitWidth: placeholder.active ? Tokens.sizes.dashboard.perfPlaceholderWidth : content.implicitWidth
    implicitHeight: placeholder.active ? placeholder.implicitHeight + Tokens.padding.extraLarge * 2 : content.implicitHeight

    Loader {
        id: placeholder

        anchors.centerIn: parent
        active: !(Config.dashboard.performance.showCpu && Cpu.devices.length > 0) && !(Config.dashboard.performance.showGpu && Gpu.devices.length > 0) && !Config.dashboard.performance.showMemory && !Config.dashboard.performance.showStorage && !Config.dashboard.performance.showNetwork && !(UPower.displayDevice.isLaptopBattery && Config.dashboard.performance.showBattery)
        asynchronous: true

        sourceComponent: ColumnLayout {
            spacing: Tokens.spacing.medium

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: "tune"
                fontStyle: Tokens.font.icon.builders.extraLarge.scale(2).build()
                color: Colours.palette.onSurfaceVariant
            }

            StyledText {
                Layout.topMargin: -Tokens.spacing.small
                Layout.alignment: Qt.AlignHCenter
                text: Tr.tr("No widgets enabled")
                font: Tokens.font.title.large
                color: Colours.palette.onSurface
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Tr.tr("Enable widgets in the dashboard settings")
                font: Tokens.font.body.small
                color: Colours.palette.onSurfaceVariant
            }
        }
    }

    RowLayout {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        spacing: Tokens.spacing.medium
        visible: !placeholder.active

        ColumnLayout {
            id: mainColumn

            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            RowLayout {
                spacing: Tokens.spacing.medium
                visible: cpuRepeater.count > 0 || gpuRepeater.count > 0

                Repeater {
                    id: cpuRepeater

                    model: Config.dashboard.performance.showCpu ? Cpu.devices : []

                    delegate: Loader {
                        required property var modelData

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: active
                        active: true

                        sourceComponent: HeroCard {
                            icon: "memory"
                            label: Cpu.devices.length > 1 ? Tr.tr("CPU %1").arg(modelData.socket + 1) : Tr.tr("CPU")
                            subLabel: modelData.name
                            usage: modelData.percentage
                            temperature: modelData.temperature
                            accent: Colours.palette.primary

                            ServiceRef {
                                service: Cpu
                            }
                        }
                    }
                }

                Repeater {
                    id: gpuRepeater

                    model: Config.dashboard.performance.showGpu ? Gpu.devices : []

                    delegate: Loader {
                        required property var modelData

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: active
                        active: true

                        sourceComponent: HeroCard {
                            icon: "desktop_windows"
                            label: Tr.tr("GPU")
                            subLabel: modelData.name || (modelData.detecting ? Tr.tr("Detecting GPU...") : Tr.trCtx("None", "GPU name"))
                            usage: modelData.percentage
                            temperature: modelData.temperature
                            accent: Colours.palette.secondary

                            ServiceRef {
                                service: Gpu
                            }
                        }
                    }
                }
            }

            RowLayout {
                spacing: Tokens.spacing.medium
                visible: storageCard.active || networkCard.active || memoryCard.active

                WrappedLoader {
                    id: storageCard

                    active: Config.dashboard.performance.showStorage
                    sourceComponent: StorageCard {}
                }

                WrappedLoader {
                    id: networkCard

                    active: Config.dashboard.performance.showNetwork
                    sourceComponent: NetworkCard {}
                }

                WrappedLoader {
                    id: memoryCard

                    active: Config.dashboard.performance.showMemory
                    sourceComponent: MemoryCard {}
                }
            }
        }

        WrappedLoader {
            Layout.fillWidth: false
            active: UPower.displayDevice.isLaptopBattery && Config.dashboard.performance.showBattery
            sourceComponent: BatteryTank {}
        }
    }

    component WrappedLoader: Loader {
        Layout.fillWidth: true
        Layout.fillHeight: true
        visible: active
    }
}
