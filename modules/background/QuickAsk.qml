pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.containers
import qs.services

// Right-click Coco: a one-line question box under it; the answer comes back in Coco's speech bubble.
Variants {
    model: Screens.screens

    StyledWindow {
        id: win

        required property ShellScreen modelData

        readonly property bool open: Bit.askOpen && Bit.desktop && modelData.name === Bit.homeScreen

        function place(): void {
            const bx = Bit.spotX >= 0 ? Bit.spotX : screen.width - 176;
            const by = Bit.spotY >= 0 ? Bit.spotY : screen.height - 356;
            const below = by + 150;
            px = Math.max(8, Math.min(screen.width - width - 8, bx + 48 - width / 2));
            py = below + height + 8 <= screen.height ? below : Math.max(8, by - height - 40);
        }

        property real px: 0
        property real py: 0

        screen: modelData
        name: "quickask"
        visible: open
        onOpenChanged: {
            if (open) {
                place();
                input.text = "";
                input.forceActiveFocus();
            }
        }

        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        exclusionMode: ExclusionMode.Ignore
        anchors.top: true
        anchors.left: true
        margins.top: py
        margins.left: px
        implicitWidth: 340
        implicitHeight: 52

        HyprlandFocusGrab {
            active: win.visible && win.open
            windows: [win]
            onCleared: Bit.askOpen = false
        }

        Shortcut {
            sequence: "Escape"
            onActivated: Bit.askOpen = false
        }

        function send(): void {
            if (input.text.trim().length === 0 || Bit.askPending)
                return;
            Bit.ask(input.text);
            Bit.askOpen = false;
        }

        StyledRect {
            anchors.fill: parent
            anchors.margins: 2
            color: Colours.palette.m3surfaceContainerHigh
            radius: Tokens.rounding.full
            border.width: 1
            border.color: input.activeFocus ? Colours.palette.m3primary : Qt.alpha(Colours.palette.m3primary, 0.28)

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.large
                anchors.rightMargin: Tokens.padding.small
                spacing: Tokens.spacing.small

                TextInput {
                    id: input

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: Colours.palette.m3onSurface
                    font.pointSize: Tokens.font.body.medium.pointSize
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    focus: true
                    onAccepted: win.send()

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Tr.tr("Ask %1 anything...").arg(Bit.name)
                        color: Colours.palette.m3outline
                        font: input.font
                        visible: !input.text
                    }
                }

                IconButton {
                    icon: "forum"
                    type: IconButton.Text
                    onClicked: {
                        Bit.askOpen = false;
                        ShellState.forActive().aiChat = true;
                    }
                }

                IconButton {
                    icon: "send"
                    type: IconButton.Filled
                    disabled: input.text.trim().length === 0 || Bit.askPending
                    onClicked: win.send()
                }
            }
        }
    }
}
