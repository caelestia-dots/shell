pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

StyledWindow {
    id: root

    property var bindings: []
    property bool failed

    signal dismissed

    function readBindings(output: string): void {
        const modifiers = ["Shift", "Caps Lock", "Ctrl", "Alt", "Mod2", "Mod3", "Super", "Mod5"];
        try {
            const seen = new Set();
            const rows = [];
            for (const bind of JSON.parse(output)) {
                const action = bind.description?.trim();
                const key = bind.key || (bind.keycode > 0 ? Tr.tr("Keycode %1").arg(bind.keycode) : "");
                if (!action || !key)
                    continue;

                const keys = modifiers.filter((_, i) => (bind.modmask & (1 << i)) !== 0);
                keys.push(key);
                const submap = bind.submap;
                const id = JSON.stringify([action, keys, submap]);
                if (seen.has(id))
                    continue;
                seen.add(id);
                rows.push({
                    action,
                    keys,
                    submap
                });
            }
            bindings = rows;
        } catch (error) {
            failed = true;
        }
    }

    name: "shortcuts"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    screen: Quickshell.screens.find(s => s.name === Hypr.focusedMonitor?.name) ?? Quickshell.screens[0] ?? null
    exclusionMode: ExclusionMode.Ignore

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    Process {
        id: query

        command: ["hyprctl", "-j", "binds"]
        running: true
        stdout: StdioCollector {
            id: output
        }

        onExited: code => {
            if (code === 0)
                Qt.callLater(() => root.readBindings(output.text));
            else
                root.failed = true;
        }
    }

    Shortcut {
        sequence: "Escape"
        onActivated: root.dismissed()
    }

    Rectangle {
        id: backdrop

        anchors.fill: parent
        color: Qt.alpha(Colours.palette.m3scrim, 0.55)

        TapHandler {
            onTapped: point => {
                if (!panel.contains(panel.mapFromItem(backdrop, point.position)))
                    root.dismissed();
            }
        }
    }

    StyledRect {
        id: panel

        anchors.centerIn: parent
        width: Math.min(1050, parent.width - Tokens.padding.large * 2)
        height: Math.min(content.implicitHeight + Tokens.padding.large * 2, parent.height - Tokens.padding.large * 2)
        color: Colours.tPalette.m3surfaceContainer
        radius: Tokens.rounding.large
        clip: true

        ColumnLayout {
            id: content

            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.medium

            RowLayout {
                Layout.fillWidth: true

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Keyboard shortcuts")
                    font: Tokens.font.headline.small
                }

                TextButton {
                    text: Tr.tr("Close")
                    onClicked: root.dismissed()
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.bindings.length === 0
                wrapMode: Text.WordWrap
                color: Colours.palette.m3onSurfaceVariant
                text: {
                    if (root.failed)
                        return Tr.tr("Could not read Hyprland shortcuts.");
                    if (query.running)
                        return Tr.tr("Loading shortcuts…");
                    return Tr.tr("No shortcut descriptions found. Add a description to a Hyprland binding to show it here.");
                }
            }

            Flickable {
                id: list

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: grid.implicitHeight
                visible: root.bindings.length > 0
                contentWidth: width
                contentHeight: grid.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                ScrollBar.vertical: StyledScrollBar {
                    flickable: list
                    policy: ScrollBar.AsNeeded
                }

                GridLayout {
                    id: grid

                    width: list.width - Tokens.padding.small
                    columns: width >= 780 ? 2 : 1
                    columnSpacing: Tokens.spacing.medium
                    rowSpacing: Tokens.spacing.small

                    Repeater {
                        model: root.bindings

                        StyledRect {
                            id: row

                            required property var modelData

                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: entry.implicitHeight + Tokens.padding.small * 2
                            color: Colours.tPalette.m3surfaceContainerHigh
                            radius: Tokens.rounding.medium

                            ColumnLayout {
                                id: entry

                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.margins: Tokens.padding.medium
                                spacing: Tokens.spacing.small

                                StyledText {
                                    Layout.fillWidth: true
                                    text: row.modelData.submap && row.modelData.submap !== "default" ? Tr.tr("%1 [%2]").arg(row.modelData.action).arg(row.modelData.submap) : row.modelData.action
                                    wrapMode: Text.Wrap
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: Tokens.spacing.small

                                    Repeater {
                                        model: row.modelData.keys

                                        StyledRect {
                                            id: keycap

                                            required property string modelData

                                            implicitWidth: label.implicitWidth + Tokens.padding.medium * 2
                                            implicitHeight: label.implicitHeight + Tokens.padding.extraSmall * 2
                                            color: Colours.tPalette.m3surface
                                            radius: Tokens.rounding.small

                                            StyledText {
                                                id: label

                                                anchors.centerIn: parent
                                                text: keycap.modelData
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
