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

        SectionHeader {
            first: true
            text: Tr.tr("Workspaces")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Sequential numbering")
            subtext: Tr.tr("Number workspaces 1, 2, 3 by position instead of showing their real IDs")
            checked: GlobalConfig.missionControl.sequentialNumbering
            onToggled: GlobalConfig.missionControl.sequentialNumbering = checked
        }

        ToggleRow {
            last: true
            enabled: GlobalConfig.missionControl.sequentialNumbering
            opacity: enabled ? 1 : 0.5
            text: Tr.tr("Auto Compaction")
            subtext: Tr.tr("Automatically delete gaps between workspaces. Off: emptied workspaces are kept")
            checked: GlobalConfig.missionControl.dynamicWorkspaces
            onToggled: GlobalConfig.missionControl.dynamicWorkspaces = checked
        }

        SectionHeader {
            text: Tr.tr("Mission control")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Mission control")
            subtext: Tr.tr("Workspace overview to switch focus and drag windows between them")
            checked: GlobalConfig.missionControl.enabled
            onToggled: GlobalConfig.missionControl.enabled = checked
        }

        ToggleRow {
            text: Tr.tr("Type to search")
            subtext: Tr.tr("Type to search apps, or press Super for the launcher")
            enabled: GlobalConfig.missionControl.enabled
            opacity: enabled ? 1 : 0.5
            checked: GlobalConfig.missionControl.typeToSearch
            onToggled: GlobalConfig.missionControl.typeToSearch = checked
        }

        ToggleRow {
            text: Tr.tr("Show on window drag (Single Monitor only)")
            subtext: Tr.tr("Super + drag a window onto the indicator to move it between workspaces")
            enabled: GlobalConfig.missionControl.enabled
            opacity: enabled ? 1 : 0.5
            checked: GlobalConfig.missionControl.onDrag
            onToggled: GlobalConfig.missionControl.onDrag = checked
        }

        ToggleRow {
            text: Tr.tr("Focus on moved window")
            subtext: Tr.tr("Switch focus to the workspace where you drop a window")
            enabled: GlobalConfig.missionControl.enabled
            opacity: enabled ? 1 : 0.5
            checked: GlobalConfig.missionControl.followWindow
            onToggled: GlobalConfig.missionControl.followWindow = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Show hints")
            subtext: Tr.tr("Keyboard and gesture hints under the workspace strip")
            enabled: GlobalConfig.missionControl.enabled
            opacity: enabled ? 1 : 0.5
            checked: GlobalConfig.missionControl.showHints
            onToggled: GlobalConfig.missionControl.showHints = checked
        }

        SectionHeader {
            text: Tr.tr("Indicator")
        }

        StepperRow {
            first: true
            // TRANSLATORS: the number of workspaces shown on the bar
            label: Tr.trCtx("Shown", "bar workspaces")
            subtext: Tr.tr("Workspaces visible in the indicator at once")
            value: Config.bar.workspaces.shown
            from: 1
            to: 20
            stepSize: 1
            onMoved: v => GlobalConfig.bar.workspaces.shown = v
        }

        ToggleRow {
            text: Tr.trCtx("Active indicator", "bar workspaces")
            checked: Config.bar.workspaces.activeIndicator
            onToggled: GlobalConfig.bar.workspaces.activeIndicator = checked
        }

        ToggleRow {
            text: Tr.trCtx("Active trail", "bar workspaces")
            checked: Config.bar.workspaces.activeTrail
            onToggled: GlobalConfig.bar.workspaces.activeTrail = checked
        }

        ToggleRow {
            text: Tr.trCtx("Occupied background", "bar workspaces")
            checked: Config.bar.workspaces.occupiedBg
            onToggled: GlobalConfig.bar.workspaces.occupiedBg = checked
        }

        ToggleRow {
            text: Tr.trCtx("Show unoccupied", "bar workspaces")
            subtext: Tr.tr("Controlled by Auto Compaction")
            enabled: false
            opacity: 0.5
            checked: !(GlobalConfig.missionControl.sequentialNumbering && GlobalConfig.missionControl.dynamicWorkspaces)
        }

        ToggleRow {
            text: Tr.trCtx("Per monitor", "bar workspaces")
            subtext: Tr.tr("Hide workspaces not on the current monitor")
            checked: Config.bar.workspaces.perMonitor
            onToggled: GlobalConfig.bar.workspaces.perMonitor = checked
        }

        ToggleRow {
            text: Tr.trCtx("Show windows", "bar workspaces")
            subtext: Tr.tr("Show icons of open windows on each workspace")
            checked: Config.bar.workspaces.showWindows
            onToggled: GlobalConfig.bar.workspaces.showWindows = checked
        }

        ToggleRow {
            text: Tr.trCtx("Windows on special workspaces", "bar workspaces")
            checked: Config.bar.workspaces.showWindowsOnSpecialWorkspaces
            onToggled: GlobalConfig.bar.workspaces.showWindowsOnSpecialWorkspaces = checked
        }

        StepperRow {
            last: true
            // TRANSLATORS: maximum number of window icons shown per workspace
            label: Tr.trCtx("Max window icons", "bar workspaces")
            value: Config.bar.workspaces.maxWindowIcons
            from: 0
            to: 20
            stepSize: 1
            onMoved: v => GlobalConfig.bar.workspaces.maxWindowIcons = v
        }
    }
}
