pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services

Item {
    id: root

    signal close

    implicitWidth: card.implicitWidth
    implicitHeight: card.implicitHeight

    Component.onCompleted: {
        DisplayMode.refreshConnected();
        const tiles = [pcOnlyBtn, mirrorBtn, extendBtn, secondOnlyBtn];
        tiles[Math.max(0, DisplayMode.currentMode)].forceActiveFocus();
    }

    Elevation {
        anchors.fill: card
        radius: card.radius
        level: 2
    }

    StyledRect {
        id: card

        implicitWidth: column.implicitWidth + Tokens.padding.large * 2
        implicitHeight: column.implicitHeight + Tokens.padding.large * 2
        radius: Tokens.rounding.large
        color: Colours.palette.m3surfaceContainerLow

        ColumnLayout {
            id: column

            anchors.centerIn: parent
            spacing: Tokens.spacing.medium

            ColumnLayout {
                Layout.leftMargin: Tokens.padding.small
                spacing: 0

                StyledText {
                    text: Tr.tr("Display Mode")
                    font: Tokens.font.title.medium
                }

                StyledText {
                    text: DisplayMode.externalConnected ? Tr.tr("Connected: %1").arg(DisplayMode.externalName) : Tr.tr("No external monitor connected")
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            RowLayout {
                spacing: Tokens.spacing.small

                ModeTile {
                    id: pcOnlyBtn

                    mode: DisplayMode.PcOnly
                    text: Tr.tr("PC screen only")
                    modeEnabled: true

                    KeyNavigation.right: mirrorBtn
                }

                ModeTile {
                    id: mirrorBtn

                    mode: DisplayMode.Mirror
                    text: Tr.tr("Duplicate / Mirror")
                    modeEnabled: DisplayMode.externalConnected

                    KeyNavigation.left: pcOnlyBtn
                    KeyNavigation.right: extendBtn
                }

                ModeTile {
                    id: extendBtn

                    mode: DisplayMode.Extend
                    text: Tr.tr("Extend")
                    modeEnabled: DisplayMode.externalConnected

                    KeyNavigation.left: mirrorBtn
                    KeyNavigation.right: secondOnlyBtn
                }

                ModeTile {
                    id: secondOnlyBtn

                    mode: DisplayMode.SecondOnly
                    text: Tr.tr("Second screen only")
                    modeEnabled: DisplayMode.externalConnected

                    KeyNavigation.left: extendBtn
                }
            }
        }
    }

    // Tiny two-monitor diagram: lit screens are active in the mode, outlined ones are off.
    component Pictogram: Item {
        id: pic

        required property int mode
        required property color colour

        readonly property var lap: [
            {x: 0, y: 6, w: 42, h: 30, lit: true},
            {x: 6, y: 2, w: 46, h: 32, lit: true},
            {x: 0, y: 6, w: 42, h: 30, lit: true},
            {x: 0, y: 6, w: 42, h: 30, lit: false}
        ][mode]
        readonly property var ext: [
            {x: 50, y: 6, w: 42, h: 30, lit: false},
            {x: 38, y: 14, w: 46, h: 32, lit: true},
            {x: 50, y: 6, w: 42, h: 30, lit: true},
            {x: 50, y: 6, w: 42, h: 30, lit: true}
        ][mode]

        implicitWidth: 92
        implicitHeight: 52

        Screen {
            geo: pic.ext
            colour: pic.colour
            fillOpacity: pic.mode === DisplayMode.Mirror ? 0.4 : 1
        }

        Screen {
            geo: pic.lap
            colour: pic.colour
        }

        StyledRect {
            x: pic.lap.x - 3
            y: pic.lap.y + pic.lap.h + 3
            width: pic.lap.w + 6
            height: 3
            radius: 2
            color: pic.colour
            opacity: pic.lap.lit ? 1 : 0.35
        }
    }

    component Screen: StyledRect {
        required property var geo
        required property color colour
        property real fillOpacity: 1

        x: geo.x
        y: geo.y
        width: geo.w
        height: geo.h
        radius: Tokens.rounding.small
        color: geo.lit ? Qt.alpha(colour, fillOpacity) : "transparent"
        border.width: 2
        border.color: Qt.alpha(colour, geo.lit ? 1 : 0.35)
    }

    component ModeTile: ButtonBase {
        id: tile

        required property int mode
        required property bool modeEnabled
        property alias text: label.text

        Layout.fillHeight: true
        horizontalPadding: Tokens.padding.large
        verticalPadding: Tokens.padding.large
        implicitWidth: 128 + horizontalPadding * 2
        implicitHeight: content.implicitHeight + verticalPadding * 2

        checked: DisplayMode.currentMode === mode
        disabled: !modeEnabled

        activeColour: Colours.palette.m3primaryContainer
        activeOnColour: Colours.palette.m3onPrimaryContainer
        inactiveColour: activeFocus ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainer
        inactiveOnColour: activeFocus ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface

        function apply(): void {
            if (tile.disabled)
                return;
            DisplayMode.apply(tile.mode);
            root.close();
        }

        onClicked: apply()

        Keys.onEnterPressed: apply()
        Keys.onReturnPressed: apply()
        Keys.onEscapePressed: root.close()

        ColumnLayout {
            id: content

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: tile.verticalPadding
            width: parent.width - tile.horizontalPadding * 2
            spacing: Tokens.spacing.medium

            Pictogram {
                Layout.alignment: Qt.AlignHCenter
                mode: tile.mode
                colour: tile.onColour
            }

            StyledText {
                id: label

                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                color: tile.onColour
                font.weight: tile.internalChecked ? Font.Medium : Font.Normal
            }
        }
    }
}
