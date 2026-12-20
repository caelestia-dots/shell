pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.nexus

ItemList {
    id: root

    required property NexusState nState
    property int limit: 0 // 0 = show all
    property bool enableFilter

    signal networkSelected(ap: Nmcli.AccessPoint)

    function networkFilter(ap: Nmcli.AccessPoint): bool {
        return true;
    }

    showList: Nmcli.wifiEnabled
    placeholderIcon: Nmcli.wifiEnabled ? "wifi_find" : "signal_wifi_off"
    placeholderText: Nmcli.wifiEnabled ? Tr.tr("No networks found") : Tr.tr("Wi-Fi disabled")
    extraHeight: Nmcli.scanning ? Tokens.rounding.extraSmall : 0 // Inline so it isn't affected by anim
    list.anchors.top: scanningIndicator.bottom

    model: ScriptModel {
        values: {
            const connecting = Nmcli.connectingSsid();
            // Lower rank sorts higher in the list
            const rank = n => n.active ? 0 : n.ssid === connecting ? 1 : Nmcli.hasSavedProfile(n.ssid) ? 2 : 3;
            const sorted = [...Nmcli.networks].sort((a, b) => rank(a) - rank(b) || b.strength - a.strength);
            if (root.limit > 0 && sorted.length > root.limit)
                sorted.length = root.limit;
            return root.enableFilter ? sorted.filter(root.networkFilter) : sorted;
        }
    }

    delegate: StateLayer {
        id: network

        required property int index
        required property var modelData
        property bool currentSelected
        property real textOpacity: disabled ? 0.5 : 1

        // Inline password prompt / error state for this row
        property bool askPassword
        property bool passwordBusy
        property bool showPassword
        property bool passwordError
        property string connectError
        readonly property bool showExtra: network.askPassword || network.connectError.length > 0

        function submitPassword(): void {
            const pw = passwordField.text;
            if (pw.length < 8) {
                network.passwordError = true;
                passwordField.forceActiveFocus();
                return;
            }
            network.passwordError = false;
            network.connectError = "";
            network.passwordBusy = true;
            passwordTimeout.restart();
            NetworkConnection.connectWithPassword(network.modelData, pw, result => {
                if (!network.passwordBusy)
                    return;
                network.passwordBusy = false;
                passwordTimeout.stop();
                if (result && result.success) {
                    network.askPassword = false;
                    passwordField.text = "";
                } else {
                    network.passwordError = true;
                    passwordField.text = "";
                    // The attempt left a profile with the wrong password: remove it so a retry starts clean
                    Nmcli.discardNewProfile(network.modelData.ssid);
                    passwordField.forceActiveFocus();
                }
            });
        }

        disabled: network.currentSelected || Nmcli.connectingSsid() === modelData.ssid

        anchors.left: root.list.contentItem.left
        anchors.right: root.list.contentItem.right
        implicitHeight: networkLayout.implicitHeight + networkLayout.anchors.margins * 2 + (extraPanel.visible ? extraPanel.implicitHeight + Tokens.padding.large * 2 : 0)
        radius: Tokens.rounding.extraSmall
        bottomLeftRadius: root?.last && index === root.list.count - 1 ? Tokens.rounding.extraLarge : radius
        bottomRightRadius: root?.last && index === root.list.count - 1 ? Tokens.rounding.extraLarge : radius
        anchors.fill: undefined

        onClicked: {
            if (!modelData.active) {
                if (network.askPassword)
                    return;
                network.connectError = "";
                network.passwordError = false;
                currentSelected = true;
                root.networkSelected(modelData);
                NetworkConnection.handleConnect(modelData, null, ap => {
                    // Password required (or the saved profile has none): ask for it right here
                    network.currentSelected = false;
                    network.askPassword = true;
                    Qt.callLater(() => passwordField.forceActiveFocus());
                }, result => {
                    if (!result || result.needsPassword)
                        return;
                    if (result.success) {
                        network.connectError = "";
                    } else {
                        network.currentSelected = false;
                        network.connectError = Nmcli.friendlyError(result.error);
                    }
                });
            } else {
                // Active network: open its detail/settings sub-page.
                root.nState.selectedNetworkSsid = modelData.ssid;
                root.nState.networkDetailsFromSaved = false;
                root.nState.openSubPage(3);
            }
        }

        Behavior on textOpacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Connections {
            function onActiveChanged(): void {
                if (network.modelData.active)
                    network.currentSelected = false;
            }

            target: network.modelData
        }

        Connections {
            function onNetworkSelected(ap: Nmcli.AccessPoint): void {
                if (ap !== network.modelData)
                    network.currentSelected = false;
            }

            target: root
        }

        // Never stay greyed out or spinning if NetworkManager never answers
        Timer {
            interval: 60000
            running: network.currentSelected
            onTriggered: network.currentSelected = false
        }

        Timer {
            id: passwordTimeout

            interval: 60000
            onTriggered: {
                network.passwordBusy = false;
                network.passwordError = true;
                network.connectError = Tr.tr("Timed out - check the signal and try again");
                Nmcli.discardNewProfile(network.modelData.ssid);
            }
        }

        ColumnLayout {
            id: extraPanel

            anchors.top: networkLayout.bottom
            anchors.topMargin: Tokens.padding.large
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Tokens.padding.extraLarge
            anchors.rightMargin: Tokens.padding.extraLarge
            spacing: Tokens.spacing.small
            visible: network.showExtra && !network.modelData.active

            RowLayout {
                Layout.fillWidth: true
                visible: network.askPassword
                spacing: Tokens.spacing.small

                StyledTextField {
                    id: passwordField

                    Layout.fillWidth: true
                    enabled: !network.passwordBusy
                    placeholderText: Tr.tr("Password")
                    leadingIcon: "key"
                    echoMode: network.showPassword ? TextInput.Normal : TextInput.Password
                    trailingIcon: network.showPassword ? "visibility_off" : "visibility"
                    isError: network.passwordError
                    errorText: network.connectError.length > 0 ? network.connectError : Tr.tr("Wrong password - try again")
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText

                    onAccepted: network.submitPassword()

                    // The trailing icon is display-only, so a click area over it toggles the password
                    MouseArea {
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        width: passwordField.trailingOffset + Tokens.padding.medium
                        cursorShape: Qt.PointingHandCursor

                        onClicked: {
                            network.showPassword = !network.showPassword;
                            passwordField.forceActiveFocus();
                        }
                    }
                }

                TextButton {
                    Layout.fillHeight: true
                    isRound: true
                    type: TextButton.Tonal
                    enabled: !network.passwordBusy
                    text: Tr.trCtx("Cancel", "button")

                    onClicked: {
                        network.askPassword = false;
                        network.showPassword = false;
                        network.passwordError = false;
                        network.connectError = "";
                        passwordField.text = "";
                    }
                }

                TextButton {
                    Layout.fillHeight: true
                    isRound: true
                    type: TextButton.Filled
                    enabled: !network.passwordBusy
                    text: network.passwordBusy ? Tr.tr("Connecting...") : Tr.tr("Connect")

                    onClicked: network.submitPassword()
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: network.connectError.length > 0 && !network.askPassword
                text: network.connectError
                color: Colours.palette.m3error
                font: Tokens.font.label.small
                wrapMode: Text.WordWrap
            }
        }

        RowLayout {
            id: networkLayout

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Tokens.padding.large
            anchors.leftMargin: Tokens.padding.extraLarge
            anchors.rightMargin: Tokens.padding.extraLarge
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: Icons.getNetworkIcon(network.modelData.strength)
                color: network.modelData.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.medium
                opacity: network.textOpacity
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                opacity: network.textOpacity

                StyledText {
                    Layout.fillWidth: true
                    text: Nmcli.displaySsid(network.modelData.ssid)
                    font: Tokens.font.body.small
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        const net = network.modelData;
                        // live status: connecting detail, connected / no internet / sign-in, or saved
                        const status = Nmcli.statusFor(net, false);
                        if (status)
                            // TRANSLATORS: %1 = security type, %2 = connection status
                            return Tr.trCtx("Security: %1 • %2", "network security and status").arg(net.security).arg(status);
                        return Tr.trCtx("Security: %1", "network security").arg(net.security);
                    }
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }

            AnimLoader {
                sourceComp: Nmcli.connectingSsid() === network.modelData.ssid ? loadingComp : iconComp

                Component {
                    id: iconComp

                    MaterialIcon {
                        text: network.modelData.active ? "settings" : "lock"
                        color: network.modelData.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.medium
                        opacity: network.textOpacity
                    }
                }

                Component {
                    id: loadingComp

                    LoadingIndicator {
                        implicitSize: Math.round(Tokens.font.icon.medium.pointSize * 1.3)
                    }
                }
            }
        }
    }

    StyledProgressBar {
        id: scanningIndicator

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: 1
        implicitHeight: Nmcli.scanning ? Tokens.rounding.extraSmall : 0
        indeterminate: true

        Behavior on implicitHeight {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }
}
