pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls

CustomMouseArea {
    id: root

    signal dateSelected(date selectedDate)

    property date currentDate: new Date()
    property bool interactive: true

    readonly property int currMonth: currentDate.getMonth()
    readonly property int currYear: currentDate.getFullYear()
    readonly property bool isCurrentMonth: {
        const now = new Date();
        return currMonth === now.getMonth() && currYear === now.getFullYear();
    }

    function goToToday(): void {
        currentDate = new Date();
    }

    function changeMonth(offset: int): void {
        currentDate = new Date(currYear, currMonth + offset, 1);
    }

    function onWheel(event: WheelEvent): void {
        if (event.angleDelta.y > 0)
            changeMonth(-1);
        else if (event.angleDelta.y < 0)
            changeMonth(1);
    }

    implicitWidth: 300
    implicitHeight: layout.implicitHeight

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Tokens.spacing.extraSmall

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.extraSmall

            IconButton {
                isRound: true
                icon: "chevron_left"
                type: IconButton.Text
                font: Tokens.font.icon.builders.small.weight(Font.Bold).build()
                padding: Tokens.padding.small
                onClicked: root.changeMonth(-1)
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                implicitWidth: monthTitle.implicitWidth + Tokens.padding.large * 2
                implicitHeight: monthTitle.implicitHeight + Tokens.padding.extraSmall * 2

                StateLayer {
                    color: Colours.palette.primary
                    radius: pressed ? Tokens.rounding.small : height / 2
                    disabled: root.isCurrentMonth
                    onClicked: root.goToToday()

                    Behavior on radius {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }
                }

                StyledText {
                    id: monthTitle

                    anchors.centerIn: parent
                    text: grid.title
                    color: Colours.palette.primary
                    font: Tokens.font.title.builders.small.capitalisation(Font.Capitalize).build()
                }
            }

            IconButton {
                isRound: true
                icon: "chevron_right"
                type: IconButton.Text
                font: Tokens.font.icon.builders.small.weight(Font.Bold).build()
                padding: Tokens.padding.small
                onClicked: root.changeMonth(1)
            }
        }

        DayOfWeekRow {
            Layout.fillWidth: true
            locale: grid.locale

            delegate: StyledText {
                required property var model

                horizontalAlignment: Text.AlignHCenter
                text: model.shortName
                font: Tokens.font.body.builders.small.weight(Font.Medium).build()
                color: model.day === 0 || model.day === 6 ? Colours.palette.tertiary : Colours.palette.onSurfaceVariant
            }
        }

        MonthGrid {
            id: grid

            Layout.fillWidth: true
            month: root.currMonth
            year: root.currYear
            locale: Tr.locale
            spacing: 3

            delegate: Item {
                id: day

                required property var model

                readonly property bool isWeekend: {
                    const dayOfWeek = model.date.getDay();
                    return dayOfWeek === 0 || dayOfWeek === 6;
                }

                implicitWidth: implicitHeight
                implicitHeight: Math.max(dayText.implicitHeight + Tokens.padding.small, 30)

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.min(parent.width, parent.height)
                    height: width
                    radius: width / 2
                    color: {
                        if (day.model.today)
                            return Colours.palette.primary;
                        if (root.interactive && dayMouse.containsMouse)
                            return Qt.alpha(Colours.palette.onSurface, 0.08);
                        return "transparent";
                    }
                }

                StyledText {
                    id: dayText

                    anchors.centerIn: parent
                    text: grid.locale.toString(day.model.day)
                    color: day.model.today ? Colours.palette.onPrimary : day.isWeekend ? Colours.palette.tertiary : Colours.palette.onSurfaceVariant
                    opacity: day.model.month === grid.month || day.model.today ? 1 : 0.4
                    font: Tokens.font.body.small
                }

                MouseArea {
                    id: dayMouse

                    anchors.fill: parent
                    enabled: root.interactive
                    hoverEnabled: root.interactive
                    cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: root.dateSelected(day.model.date)
                }
            }
        }
    }
}
