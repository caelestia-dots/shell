pragma ComponentBehavior: Bound

import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Workspaces")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        StepperRow {
            first: true
            settingAnchor: "bar-ws-shown"
            searchIcon: "format_list_numbered"
            // TRANSLATORS: the number of workspaces shown on the bar
            label: Tr.trCtx("Shown", "bar workspaces")
            subtext: Tr.tr("Number of workspaces displayed")
            value: GlobalConfig.bar.workspaces.shown
            from: 1
            to: 20
            stepSize: 1
            onMoved: v => GlobalConfig.bar.workspaces.shown = v
        }

        ToggleRow {
            settingAnchor: "bar-ws-active-indicator"
            searchIcon: "radio_button_checked"
            text: Tr.trCtx("Active indicator", "bar workspaces")
            checked: GlobalConfig.bar.workspaces.activeIndicator
            onToggled: GlobalConfig.bar.workspaces.activeIndicator = checked
        }

        ToggleRow {
            settingAnchor: "bar-ws-active-trail"
            searchIcon: "gesture"
            text: Tr.trCtx("Active trail", "bar workspaces")
            checked: GlobalConfig.bar.workspaces.activeTrail
            onToggled: GlobalConfig.bar.workspaces.activeTrail = checked
        }

        ToggleRow {
            settingAnchor: "bar-ws-occupied-background"
            searchIcon: "layers"
            text: Tr.trCtx("Occupied background", "bar workspaces")
            checked: GlobalConfig.bar.workspaces.occupiedBg
            onToggled: GlobalConfig.bar.workspaces.occupiedBg = checked
        }

        ToggleRow {
            settingAnchor: "bar-ws-show-empty"
            searchIcon: "check_box_outline_blank"
            text: Tr.trCtx("Show unoccupied", "bar workspaces")
            subtext: Tr.tr("Show workspaces that are inactive and empty")
            checked: GlobalConfig.bar.workspaces.showUnoccupied
            onToggled: GlobalConfig.bar.workspaces.showUnoccupied = checked
        }

        ToggleRow {
            settingAnchor: "bar-ws-per-monitor"
            searchIcon: "desktop_windows"
            text: Tr.trCtx("Per monitor", "bar workspaces")
            subtext: Tr.tr("Hide workspaces not on the current monitor")
            checked: GlobalConfig.bar.workspaces.perMonitor
            onToggled: GlobalConfig.bar.workspaces.perMonitor = checked
        }

        ToggleRow {
            settingAnchor: "bar-ws-show-icon-workspace"
            searchIcon: "grid_view"
            text: Tr.trCtx("Show windows", "bar workspaces")
            subtext: Tr.tr("Show icons of open windows on each workspace")
            checked: GlobalConfig.bar.workspaces.showWindows
            onToggled: GlobalConfig.bar.workspaces.showWindows = checked
        }

        ToggleRow {
            settingAnchor: "bar-ws-windows-on-special-workspaces"
            searchIcon: "star"
            text: Tr.trCtx("Windows on special workspaces", "bar workspaces")
            checked: GlobalConfig.bar.workspaces.showWindowsOnSpecialWorkspaces
            onToggled: GlobalConfig.bar.workspaces.showWindowsOnSpecialWorkspaces = checked
        }

        StepperRow {
            last: true
            settingAnchor: "bar-ws-max-window-icons"
            searchIcon: "filter_9_plus"
            // TRANSLATORS: maximum number of window icons shown per workspace
            label: Tr.trCtx("Max window icons", "bar workspaces")
            value: GlobalConfig.bar.workspaces.maxWindowIcons
            from: 0
            to: 20
            stepSize: 1
            onMoved: v => GlobalConfig.bar.workspaces.maxWindowIcons = v
        }
    }
}
