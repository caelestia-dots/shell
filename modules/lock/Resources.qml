pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.components.effects
import qs.components.widgets
import qs.services
import qs.utils

StyledRect {
    id: root

    readonly property bool sessionControlsShown: GlobalConfig.lock.enableSessionControls && hover.hovered
    readonly property real fontScale: {
        const diff = width / 391 - 1; // 391 is the width at 1080 height screen
        return 1 + Math.pow(Math.abs(diff), 0.8) * Math.sign(diff);
    }

    implicitHeight: layout.implicitHeight + Tokens.padding.large * 2
    radius: Tokens.rounding.small
    color: Colours.tPalette.m3surfaceContainer

    ServiceRef {
        service: Cpu
    }

    ServiceRef {
        service: Memory
    }

    ServiceRef {
        service: Storage
    }

    HoverHandler {
        id: hover

        enabled: GlobalConfig.lock.enableSessionControls
    }

    Item {
        anchors.fill: parent
        clip: true

        Item {
            anchors.fill: parent
            anchors.margins: Tokens.padding.large

            Translate {
                id: resourcesTranslate

                y: root.sessionControlsShown ? root.height : 0

                Behavior on y {
                    Anim {}
                }
            }

            Translate {
                id: buttonsTranslate

                y: root.sessionControlsShown ? 0 : -root.height

                Behavior on y {
                    Anim {}
                }
            }

            GridLayout {
                id: layout

                anchors.left: parent.left
                anchors.right: parent.right
                columns: 2
                columnSpacing: Tokens.spacing.large
                rowSpacing: Tokens.spacing.large
                uniformCellWidths: true

                transform: resourcesTranslate
                opacity: root.sessionControlsShown ? 0 : 1

                Behavior on opacity {
                    Anim {}
                }

                Resource {
                    icon: "memory"
                    value: Strings.percentOne(Cpu.percentage)
                    fillValue: Cpu.percentage
                    colour: Colours.palette.m3primary
                    shapeColour: Colours.palette.m3secondaryContainer
                    fillColour: Qt.alpha(Colours.palette.m3secondary, 0.3)
                }

                Resource {
                    icon: "thermostat"
                    value: Units.formatSensorTemp(Cpu.temperature)
                    fillValue: Cpu.temperature / 100
                    colour: Colours.palette.m3primary
                    shapeColour: Colours.palette.m3secondaryContainer
                    fillColour: Qt.alpha(Colours.palette.m3secondary, 0.3)
                }

                Resource {
                    icon: "memory_alt"
                    value: Strings.percentOne(Memory.percentage)
                    fillValue: Memory.percentage
                    colour: Colours.palette.m3primary
                    shapeColour: Colours.palette.m3secondaryContainer
                    fillColour: Qt.alpha(Colours.palette.m3secondary, 0.3)
                }

                Resource {
                    icon: "hard_disk"
                    value: Strings.percentOne(Storage.percentage)
                    fillValue: Storage.percentage
                    colour: Colours.palette.m3primary
                    shapeColour: Colours.palette.m3secondaryContainer
                    fillColour: Qt.alpha(Colours.palette.m3secondary, 0.3)
                }
            }

            RowLayout {
                id: buttonsLayout

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.large

                transform: buttonsTranslate
                opacity: root.sessionControlsShown ? 1 : 0

                Behavior on opacity {
                    Anim {}
                }

                SessionButton {
                    icon: Config.session.icons.logout
                    command: Config.session.commands.logout
                }
                SessionButton {
                    icon: Config.session.icons.shutdown
                    command: Config.session.commands.shutdown
                }
                SessionButton {
                    icon: Config.session.icons.hibernate
                    command: Config.session.commands.hibernate
                }
                SessionButton {
                    icon: Config.session.icons.reboot
                    command: Config.session.commands.reboot
                }
            }
        }
    }

    component SessionButton: IconButton {
        id: button

        required property list<string> command

        function exec(): void {
            if (!SessionManager.exec(command))
                Quickshell.execDetached(command);
        }

        Layout.fillWidth: true
        Layout.preferredHeight: width

        inactiveColour: activeFocus ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainerHigh
        inactiveOnColour: activeFocus ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
        radius: pressed ? Tokens.rounding.medium : activeFocus ? Tokens.rounding.extraLarge : Tokens.rounding.largeIncreased
        font: Tokens.font.icon.builders.large.scale(root.fontScale * 1.3).build()
        onClicked: exec()
    }

    component Resource: Item {
        id: res

        required property string icon
        required property string value
        required property color colour
        required property color shapeColour
        property color fillColour
        property real fillValue: -1

        Layout.fillWidth: true
        implicitHeight: width

        Behavior on shapeColour {
            CAnim {}
        }

        StyledRect {
            anchors.fill: parent
            radius: Tokens.rounding.small
            color: res.shapeColour
        }

        CircularProgress {
            anchors.centerIn: parent
            implicitSize: res.width * 0.85
            visible: res.fillValue >= 0
            value: res.fillValue
            strokeWidth: Math.round(res.width * 0.07)
            fgColour: res.colour
            bgColour: res.fillColour
            // wavy: true
        }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: -Tokens.spacing.extraSmall

            MaterialIcon {
                Layout.alignment: Qt.AlignHCenter
                text: res.icon
                color: Colours.palette.m3secondary
                fontStyle: Tokens.font.icon.builders.large.scale(root.fontScale * 1.5).build()
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: res.value
                color: res.colour
                font: Tokens.font.headline.builders.large.scale(root.fontScale).width(50).build()
            }
        }

        Behavior on fillValue {
            Anim {}
        }
    }
}
