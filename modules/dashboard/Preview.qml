import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services

Item {
    id: root

    property bool active: true

    readonly property var activePlayer: Players.active
    readonly property string trackTitle: activePlayer?.trackTitle || Tr.tr("Nothing playing")

    readonly property bool showDate: Config.dashboard.showDashboard
    readonly property bool showMedia: Config.dashboard.showMedia
    readonly property bool showPerf: Config.dashboard.showPerformance && perfSection.hasMetrics
    readonly property bool showWeather: Config.dashboard.showWeather

    readonly property font numFont: numericFont(Tokens.font.body.medium)

    // "01:47 am" in 12h mode: space before am/pm, not a colon (Time.timeStr is "hh:mm:A")
    readonly property string clockText: Units.twelveHourClock ? `${Time.hourStr}:${Time.minuteStr} ${Time.amPmStr.toLowerCase()}` : Time.timeStr

    function numericFont(base) {
        const f = Qt.font(base);
        f.features = Object.assign({}, f.features, {
            "tnum": 0,
            "pnum": 1
        });
        return f;
    }

    function sectionAt(x: real): string {
        let hit = "dashboard";
        for (const [item, name] of [[dateSection, "dashboard"], [mediaSection, "media"], [perfSection, "performance"], [weatherSection, "weather"], [arrowIcon, "dashboard"]]) {
            if (item.visible && x >= item.mapToItem(root, 0, 0).x)
                hit = name;
        }
        return hit;
    }

    implicitWidth: row.implicitWidth + Tokens.padding.extraLarge * 2
    implicitHeight: row.implicitHeight + Tokens.padding.medium * 2

    Component.onCompleted: Weather.reload()

    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }

    FontMetrics {
        id: metrics

        font: root.numFont
    }

    RowLayout {
        id: row

        anchors.centerIn: parent
        spacing: Tokens.spacing.medium

        // Date and time
        RowLayout {
            id: dateSection

            visible: root.showDate
            spacing: Tokens.spacing.small

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                text: Time.format("ddd d MMM")
                color: Colours.palette.onSurface
                font: root.numFont
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: {
                    void metrics.font;
                    return Math.ceil(metrics.advanceWidth(root.clockText.replace(/\d/g, "8")));
                }
                horizontalAlignment: Text.AlignRight
                text: root.clockText
                color: Colours.palette.onSurfaceVariant
                font: root.numFont
            }
        }

        Separator {
            visible: root.showDate && (root.showMedia || root.showPerf || root.showWeather)
        }

        // Media title with edge-faded marquee
        RowLayout {
            id: mediaSection

            visible: root.showMedia
            spacing: Tokens.spacing.small

            MaterialIcon {
                Layout.alignment: Qt.AlignVCenter
                animate: true
                text: root.activePlayer ? (root.activePlayer.isPlaying ? "graphic_eq" : "pause") : "music_note"
                color: Colours.palette.secondary
                fontStyle: Tokens.font.icon.builders.medium.build()
            }

            PreviewMarquee {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: Math.round(Tokens.sizes.dashboard.mediaWidth * 0.8)
                text: root.trackTitle
                running: root.active && root.showMedia
            }
        }

        Separator {
            visible: root.showMedia && (root.showPerf || root.showWeather)
        }

        PreviewPerf {
            id: perfSection

            visible: root.showPerf
            numFont: root.numFont
        }

        Separator {
            visible: root.showPerf && root.showWeather
        }

        // Weather
        RowLayout {
            id: weatherSection

            visible: root.showWeather
            spacing: Tokens.spacing.small

            MaterialIcon {
                Layout.alignment: Qt.AlignVCenter
                animate: true
                text: Weather.icon
                color: Colours.palette.secondary
                fontStyle: Tokens.font.icon.builders.medium.build()
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                animate: true
                text: Weather.temp
                color: Colours.palette.primary
                font: root.numFont
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.maximumWidth: Tokens.sizes.dashboard.weatherWidth
                animate: true
                text: Weather.city || Weather.description
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.body.medium
                elide: Text.ElideRight
            }
        }

        // Decorative expand hint
        MaterialIcon {
            id: arrowIcon

            Layout.alignment: Qt.AlignVCenter
            text: "expand_more"
            color: Colours.palette.secondary
            fontStyle: Tokens.font.icon.builders.medium.build()
        }
    }

    component Separator: StyledRect {
        Layout.fillHeight: true
        Layout.topMargin: Tokens.spacing.small
        Layout.bottomMargin: Tokens.spacing.small
        implicitWidth: 1
        color: Colours.palette.outlineVariant
        opacity: 0.5
    }
}
