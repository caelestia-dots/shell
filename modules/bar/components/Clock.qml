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

    // Align rows by glyph ink instead of the advance box: box-centred rows
    // still read as misaligned because glyph side bearings put the ink off
    // centre (tabular figures especially), so each row is shifted by the
    // offset between its ink centre and advance centre. That puts the
    // calendar icon, clock digits and am/pm marker on one visual axis.
    component InkCentredText: StyledText {
        id: row

        // Ticking rows measure a fixed reference string so the shift never
        // moves as digits change.
        property string metricsText: row.text

        TextMetrics {
            id: metrics

            text: row.metricsText
            font: row.font
        }

        transform: Translate {
            x: Math.round(metrics.advanceWidth / 2 - (metrics.tightBoundingRect.x + metrics.tightBoundingRect.width / 2))
        }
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
                id: icon

                text: "calendar_month"
                color: root.colour

                TextMetrics {
                    id: iconMetrics

                    text: icon.text
                    font: icon.font
                }

                transform: Translate {
                    x: Math.round(iconMetrics.advanceWidth / 2 - (iconMetrics.tightBoundingRect.x + iconMetrics.tightBoundingRect.width / 2))
                }
            }
        }

        Loader {
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true
            active: Config.bar.clock.showDate
            visible: active

            sourceComponent: ColumnLayout {
                spacing: layout.spacing - 4

                InkCentredText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Time.format("ddd")
                    font: Tokens.font.body.builders.small.scale(0.9).build()
                    color: root.colour
                }

                InkCentredText {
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

        InkCentredText {
            Layout.alignment: Qt.AlignHCenter
            text: Time.hourStr
            metricsText: "00"
            font: root.fontFor()
            color: root.colour
        }

        // Row margins tightened so inter-row ink gap ≈ inter-digit gap
        InkCentredText {
            Layout.topMargin: -parent.spacing - 7
            Layout.alignment: Qt.AlignHCenter
            text: Time.minuteStr
            metricsText: "00"
            font: root.fontFor()
            color: root.colour
        }

        Loader {
            Layout.topMargin: -parent.spacing - 7
            Layout.alignment: Qt.AlignHCenter
            asynchronous: true
            active: Config.bar.clock.showSeconds
            visible: active

            sourceComponent: InkCentredText {
                text: Time.format("ss")
                metricsText: "00"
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

            sourceComponent: InkCentredText {
                text: Time.amPmStr.toLowerCase()
                font: Tokens.font.body.builders.small.scale(0.9).build()
                color: root.colour
            }
        }
    }
}
