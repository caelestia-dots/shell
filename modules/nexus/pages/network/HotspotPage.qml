pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// Sub-page for configuring and starting the hotspot. Reached from the "Hotspot
// settings" row on NetworkPage via nState.openSubPage.
PageBase {
    id: root

    property bool showPassword
    property string error

    function submit(): void {
        const ssid = ssidField.text.trim();
        error = "";

        if (ssid.length === 0) {
            ssidField.isError = true;
            ssidField.forceActiveFocus();
            return;
        }
        if (passwordField.text.length < 8 || passwordField.text.length > 63) {
            passwordField.isError = true;
            passwordField.forceActiveFocus();
            return;
        }

        Hotspot.startWith(ssid, passwordField.text, bandSelect.active === band5Item, result => {
            if (result.success) {
                root.nState.closeSubPage();
            } else {
                root.error = Hotspot.errorMessage(result) || Tr.tr("Failed to start hotspot");
                passwordField.isError = true;
            }
        });
    }

    title: Tr.tr("Hotspot")
    isSubPage: true

    Component.onCompleted: Hotspot.loadProfile()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.extraSmall
            text: Hotspot.dropsWifi ? Tr.tr("Share your internet connection with other devices. Your Wi-Fi adapter can't do both, so you'll be disconnected from your current Wi-Fi network.") : Tr.tr("Share your internet connection with other devices.")
            color: Colours.palette.onSurfaceVariant
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        StyledTextField {
            id: ssidField

            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.extraSmall
            // TRANSLATORS: SSID is a protocol term, leave it untranslated
            text: Hotspot.ssid
            placeholderText: Tr.tr("Hotspot name (SSID)")
            leadingIcon: "wifi_tethering"
            errorText: Tr.tr("Hotspot name is required")
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText

            onAccepted: passwordField.forceActiveFocus()
        }

        RowLayout {
            spacing: Tokens.spacing.small

            StyledTextField {
                id: passwordField

                Layout.fillWidth: true
                text: Hotspot.password
                placeholderText: Tr.tr("Password")
                leadingIcon: "key"
                echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                // TRANSLATORS: WPA is a protocol name, leave it untranslated
                supportingText: Tr.tr("WPA passwords are 8 to 63 characters")
                errorText: root.error || Tr.tr("Password must be 8 to 63 characters")

                onAccepted: root.submit()
            }

            IconButton {
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: Tokens.padding.medium
                type: IconButton.Text
                icon: root.showPassword ? "visibility_off" : "visibility"
                onClicked: root.showPassword = !root.showPassword
            }
        }

        SelectRow {
            id: bandSelect

            first: true
            last: true
            label: Tr.tr("Band")
            subtext: Tr.tr("5 GHz is faster but not supported by every device")
            fallbackText: Tr.tr("2.4 GHz")
            fallbackIcon: "wifi"
            active: Hotspot.use5GHz ? band5Item : band24Item

            menuItems: [
                MenuItem {
                    id: band24Item

                    icon: "wifi"
                    text: Tr.tr("2.4 GHz")
                },
                MenuItem {
                    id: band5Item

                    icon: "wifi"
                    text: Tr.tr("5 GHz")
                }
            ]
        }

        RowLayout {
            Layout.alignment: Qt.AlignRight
            Layout.topMargin: Tokens.spacing.extraSmall - parent.spacing
            spacing: Tokens.spacing.small

            TextButton {
                Layout.fillHeight: true
                isRound: true
                horizontalPadding: Tokens.padding.extraLarge
                type: TextButton.Tonal
                text: Tr.trCtx("Cancel", "button")
                onClicked: root.nState.closeSubPage()
            }

            // Start/apply button, swaps to a loading spinner while busy
            ButtonBase {
                id: startBtn

                shapeMorph: true
                isRound: true
                inactiveColour: Colours.palette.primary
                inactiveOnColour: Colours.palette.onPrimary
                stateLayer.disabled: Hotspot.busy || ssidField.text.trim().length === 0

                implicitWidth: startMetrics.width + Tokens.padding.extraLarge * 2
                implicitHeight: startMetrics.height + Tokens.padding.medium * 2

                onClicked: {
                    if (!Hotspot.busy && ssidField.text.trim().length > 0)
                        root.submit();
                }

                TextMetrics {
                    id: startMetrics

                    text: Hotspot.active ? Tr.tr("Apply") : Tr.tr("Start hotspot")
                    font: startBtn.font
                }

                AnimLoader {
                    anchors.centerIn: parent
                    sourceComp: Hotspot.busy ? startLoadingComp : startTextComp
                    outAnimType: Anim.SlowEffects
                    inAnimType: Anim.SlowEffects
                }

                Component {
                    id: startLoadingComp

                    LoadingIndicator {
                        implicitSize: Math.round(Tokens.font.body.medium.pointSize * 1.4)
                        color: startBtn.onColour
                    }
                }

                Component {
                    id: startTextComp

                    StyledText {
                        text: startMetrics.text
                        font: startBtn.font
                        color: startBtn.onColour
                    }
                }
            }
        }
    }
}
