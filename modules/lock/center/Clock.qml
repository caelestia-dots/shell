pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services

Item {
    id: root

    required property real centerScale
    property real maxWidth: 600

    readonly property real hourScale: 7 * root.centerScale
    readonly property real minuteScale: (Units.twelveHourClock ? 3.8 : 7) * root.centerScale
    readonly property real fitScale: {
        const textNeeded = hourFitMetrics.advanceWidth + minuteFitMetrics.advanceWidth;
        // Leave room for the hour/minute gap and hinting/rounding differences
        // so the rendered text stays inside the column.
        const available = Math.max(0, root.maxWidth - 4 - Tokens.spacing.small);
        return textNeeded > 0 ? Math.min(1, available / textNeeded) : 1;
    }

    function calcTopOff(metrics: TextMetrics): real {
        return metrics.tightBoundingRect.y - metrics.boundingRect.y;
    }

    implicitWidth: hours.implicitWidth + minutes.implicitWidth + Tokens.spacing.small
    implicitHeight: hourMetrics.tightBoundingRect.height

    TextMetrics {
        id: hourFitMetrics

        text: Time.hourStr
        font: Tokens.font.headline.builders.large.scale(root.hourScale).width(30).build()
    }

    TextMetrics {
        id: minuteFitMetrics

        text: Time.minuteStr
        font: Tokens.font.headline.builders.large.scale(root.minuteScale).width(30).build()
    }

    StyledText {
        id: hours

        y: -root.calcTopOff(hourMetrics)
        text: Time.hourStr
        color: Colours.palette.primary
        font: Tokens.font.headline.builders.large.scale(root.hourScale * root.fitScale).width(30).build()

        TextMetrics {
            id: hourMetrics

            text: hours.text
            font: hours.font
        }
    }

    StyledText {
        id: minutes

        anchors.right: parent.right
        y: -root.calcTopOff(minuteMetrics)

        text: Time.minuteStr
        color: Colours.palette.secondary
        font: Tokens.font.headline.builders.large.scale(root.minuteScale * root.fitScale).width(30).build()

        TextMetrics {
            id: minuteMetrics

            text: minutes.text
            font: minutes.font
        }
    }

    Loader {
        anchors.left: minutes.left
        anchors.leftMargin: minuteMetrics.tightBoundingRect.x
        y: hourMetrics.tightBoundingRect.height - implicitHeight

        active: Units.twelveHourClock
        asynchronous: true

        sourceComponent: StyledRect {
            color: Colours.tPalette.surfaceContainerHigh
            radius: Tokens.rounding.large

            implicitWidth: minuteMetrics.tightBoundingRect.width
            implicitHeight: amPmMetrics.tightBoundingRect.height + Tokens.padding.large * 2

            StyledText {
                id: amPm

                anchors.centerIn: parent
                width: amPmMetrics.tightBoundingRect.width
                height: amPmMetrics.tightBoundingRect.height
                transform: Translate {
                    x: -amPmMetrics.tightBoundingRect.x
                    y: -root.calcTopOff(amPmMetrics)
                }

                text: Time.amPmStr
                color: Colours.palette.onSurface
                font: Tokens.font.headline.builders.small.scale(2 * root.centerScale * root.fitScale).width(30).build()

                TextMetrics {
                    id: amPmMetrics

                    text: amPm.text
                    font: amPm.font
                }
            }
        }
    }
}
