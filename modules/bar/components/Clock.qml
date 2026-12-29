pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services

StyledRect {
    id: root

    readonly property color colour: Colours.palette.tertiary
    readonly property int padding: Config.bar.clock.background ? Tokens.padding.medium : Tokens.padding.extraSmall
    readonly property var font: Tokens.font.body.builders.small.scale(1.1)

    // Tabular figures: every digit has the same advance width, so the clock
    // columns stop shifting as digits change (same pattern as Preview.qml)
    function withTnum(f: font): font {
        const out = Qt.font(f);
        out.features = Object.assign({}, out.features, {
            "tnum": 1
        });
        return out;
    }

    // Fixed font for every row: with tabular figures each digit occupies the
    // same advance, so no per-line scaling is needed to keep columns steady.
    // letterSpacing is absolute, tightened 1.25px from the previous scale value.
    function fontFor(): font {
        return root.withTnum(root.font.width(105).letterSpacing(-0.2).build());
    }

    implicitWidth: Tokens.sizes.bar.innerWidth
    implicitHeight: layout.implicitHeight + root.padding * 2

    color: Config.bar.clock.background ? Colours.tPalette.surfaceContainer : Qt.alpha(Colours.tPalette.surfaceContainer, 0)
    radius: Tokens.rounding.full

    ColumnLayout {
        id: layout

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        Loader {
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true
            active: Config.bar.clock.showIcon
            visible: active

            sourceComponent: MaterialIcon {
                text: "calendar_month"
                color: root.colour
            }
        }

        Loader {
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true
            active: Config.bar.clock.showDate
            visible: active

            sourceComponent: ColumnLayout {
                spacing: layout.spacing - 4

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Time.format("ddd")
                    font: Tokens.font.body.builders.small.scale(0.9).build()
                    color: root.colour
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Time.format("d")
                    font: root.withTnum(root.font.scale(1.1).build())
                    color: root.colour
                }

                StyledRect {
                    Layout.fillWidth: true
                    Layout.leftMargin: -Tokens.padding.extraSmall
                    Layout.rightMargin: -Tokens.padding.extraSmall
                    Layout.topMargin: 4
                    Layout.bottomMargin: Tokens.padding.extraSmall / 2
                    implicitHeight: 1
                    color: Colours.palette.outlineVariant
                }
            }
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            text: Time.hourStr
            font: root.fontFor()
            color: root.colour
        }

        // Row margins tightened so inter-row ink gap ≈ inter-digit gap
        StyledText {
            Layout.topMargin: -parent.spacing - 7
            Layout.alignment: Qt.AlignHCenter
            text: Time.minuteStr
            font: root.fontFor()
            color: root.colour
        }

        Loader {
            Layout.topMargin: -parent.spacing - 7
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true
            active: Config.bar.clock.showSeconds
            visible: active

            sourceComponent: StyledText {
                text: Time.format("ss")
                font: root.fontFor()
                color: root.colour
            }
        }

        Loader {
            Layout.topMargin: -parent.spacing - 7
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true
            active: Units.twelveHourClock
            visible: active

            sourceComponent: StyledText {
                text: Time.amPmStr.toLowerCase()
                font: Tokens.font.body.builders.small.scale(0.9).build()
                color: root.colour
            }
        }
    }
}
