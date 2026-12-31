pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls

Item {
    id: root

    required property PopoutState popouts
    required property ScreenState screenState

    readonly property bool dashboardAvailable: Config.dashboard.enabled && Config.dashboard.showDashboard

    function openDashboard(date: date): void {
        if (!root.dashboardAvailable)
            return;

        root.screenState.dashboardDate = date;
        root.screenState.dashboard = true;
        root.screenState.dashboardTab = 0;
        root.popouts.hasCurrent = false;
    }

    implicitWidth: 320
    implicitHeight: layout.implicitHeight

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "calendar_month"
                color: Colours.palette.primary
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                text: Tr.tr("Calendar")
                font: Tokens.font.title.small
                color: Colours.palette.onSurface
            }

            Item {
                Layout.fillWidth: true
            }

            IconTextButton {
                icon: "today"
                text: Tr.tr("Today")
                type: IconTextButton.Text
                disabled: calendar.isCurrentMonth
                onClicked: calendar.goToToday()
            }

            IconTextButton {
                visible: root.dashboardAvailable
                icon: "dashboard"
                text: Tr.tr("Dashboard")
                type: IconTextButton.Text
                onClicked: root.openDashboard(new Date())
            }
        }

        MiniCalendar {
            id: calendar

            Layout.fillWidth: true
            interactive: root.dashboardAvailable
            onDateSelected: selectedDate => root.openDashboard(selectedDate)
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.dashboardAvailable
            text: Tr.tr("Click a day to open in Dashboard")
            color: Colours.palette.onSurfaceVariant
            font: Tokens.font.label.small
            horizontalAlignment: Text.AlignHCenter
        }
    }
}
