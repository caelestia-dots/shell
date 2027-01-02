pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQml
import Quickshell.Bluetooth
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.State
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.bar.popouts as BarPopouts

StyledRect {
    id: root

    required property ScreenState screenState
    required property BarPopouts.Wrapper popouts

    readonly property var quickToggles: {
        const seenIds = new Set();

        return Config.utilities.quickToggles.values.filter(item => {
            if (!item.enabled || seenIds.has(item.id))
                return false;

            // TODO: hide wallpaper playing toggle if wallpaper is live

            if (item.id === "vpn")
                return GlobalConfig.utilities.vpn.selectedProvider.length > 0;

            seenIds.add(item.id);
            return true;
        });
    }
    readonly property int splitIndex: Math.ceil(quickToggles.length / 2)
    readonly property bool needExtraRow: quickToggles.length > 6

    implicitHeight: layout.implicitHeight + Tokens.padding.extraLargeIncreased

    radius: Tokens.rounding.large
    color: Colours.tPalette.surfaceContainer

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        StyledText {
            text: Tr.tr("Quick toggles")
            font: Tokens.font.body.medium
        }

        QuickToggleRow {
            model: root.needExtraRow ? root.quickToggles.slice(0, root.splitIndex) : root.quickToggles
        }

        QuickToggleRow {
            visible: root.needExtraRow
            model: root.needExtraRow ? root.quickToggles.slice(root.splitIndex) : []
        }
    }

    component QuickToggleRow: ButtonRow {
        property alias model: repeater.model

        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        Repeater {
            id: repeater

            delegate: DelegateChooser {
                role: "id"

                DelegateChoice {
                    roleValue: "wifi"
                    delegate: Toggle {
                        icon: "wifi"
                        checked: Nmcli.wifiEnabled
                        onClicked: Nmcli.toggleWifi()
                    }
                }
                DelegateChoice {
                    roleValue: "bluetooth"
                    delegate: Toggle {
                        icon: "bluetooth"
                        checked: Bluetooth.defaultAdapter?.enabled ?? false
                        onClicked: {
                            const adapter = Bluetooth.defaultAdapter;
                            if (adapter)
                                adapter.enabled = !adapter.enabled;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "mic"
                    delegate: Toggle {
                        icon: "mic"
                        checked: !Audio.sourceMuted
                        onClicked: {
                            const audio = Audio.source?.audio;
                            if (audio)
                                audio.muted = !audio.muted;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "settings"
                    delegate: Toggle {
                        icon: "settings"
                        inactiveOnColour: Colours.palette.onSurfaceVariant
                        isToggle: false
                        onClicked: {
                            root.screenState.utilities = false;
                            WindowFactory.create();
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "gameMode"
                    delegate: Toggle {
                        icon: "gamepad"
                        checked: RuntimeState.gameMode
                        onClicked: RuntimeState.gameMode = !RuntimeState.gameMode
                    }
                }
                DelegateChoice {
                    roleValue: "wallpaperPlaying"
                    delegate: Toggle {
                        icon: "smart_display"
                        checked: PersistentState.wallpaperPlaying
                        onClicked: PersistentState.wallpaperPlaying = !PersistentState.wallpaperPlaying
                    }
                }
                DelegateChoice {
                    roleValue: "dnd"
                    delegate: Toggle {
                        icon: "notifications_off"
                        checked: PersistentState.doNotDisturb
                        onClicked: PersistentState.doNotDisturb = !PersistentState.doNotDisturb
                    }
                }
                DelegateChoice {
                    roleValue: "vpn"
                    delegate: Toggle {
                        id: vpnToggle

                        icon: "vpn_key"
                        checked: VPN.connected && VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
                        enabled: !VPN.connecting && !VPN.disconnecting
                        isToggle: VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
                        inactiveOnColour: Colours.palette.onSurfaceVariant
                        onClicked: VPN.toggle()

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.RightButton
                            onClicked: vpnMenu.expanded = !vpnMenu.expanded
                        }

                        Menu {
                            id: vpnMenu

                            attachTo: vpnToggle
                            attachSideY: Menu.Top
                            thisSideY: Menu.Bottom
                            marginY: -Tokens.spacing.small

                            Instantiator {
                                model: VPN.providers
                                delegate: MenuItem {
                                    id: providerItem

                                    required property var modelData
                                    readonly property bool isActive: modelData.providerId === VPN.selectedProvider

                                    text: modelData.displayName || modelData.name || ("VPN " + (modelData.index + 1))
                                    icon: "vpn_key"
                                    trailingIcon: isActive ? "check" : ""
                                    onClicked: VPN.setActiveProvider(modelData.index)
                                    onIsActiveChanged: {
                                        if (isActive)
                                            vpnMenu.active = providerItem;
                                    }
                                }
                                onObjectAdded: (i, obj) => {
                                    const item = obj as MenuItem;
                                    vpnMenu.items = [...vpnMenu.items.slice(0, i), item, ...vpnMenu.items.slice(i)];
                                    if (item.isActive) // qmllint disable missing-property
                                        vpnMenu.active = item;
                                }
                                onObjectRemoved: (i, obj) => vpnMenu.items = vpnMenu.items.filter(x => x !== obj)
                            }
                        }
                    }
                }
            }
        }
    }

    component Toggle: IconButton {
        inactiveColour: Colours.layer(Colours.palette.surfaceContainerHighest, 2)
        fillWidth: true
        isToggle: true
        isRound: true
        shapeMorph: true
    }
}
