pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Dashboard")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // General
        SectionHeader {
            first: true
            text: Tr.tr("General")
        }

        ToggleRow {
            first: true
            text: Tr.trCtx("Enabled", "toggle label")
            checked: Config.dashboard.enabled
            onToggled: GlobalConfig.dashboard.enabled = checked
        }

        ToggleRow {
            text: Tr.tr("Show on hover")
            subtext: Tr.tr("Reveal when the cursor reaches the screen edge")
            checked: Config.dashboard.showOnHover
            onToggled: GlobalConfig.dashboard.showOnHover = checked
        }

        ToggleRow {
            text: Tr.tr("2-stage dashboard")
            subtext: Tr.tr("Compact dashboard on hover, click to expand")
            enabled: Config.dashboard.enabled && Config.dashboard.showOnHover
            opacity: enabled ? 1 : 0.5
            checked: Config.dashboard.twoStage
            onToggled: GlobalConfig.dashboard.twoStage = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Show clock seconds")
            subtext: Tr.tr("Display seconds for the clock in the main panel")
            checked: Config.dashboard.showClockSeconds
            onToggled: GlobalConfig.dashboard.showClockSeconds = checked
        }

        // Tabs
        SectionHeader {
            text: Tr.tr("Tabs")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Dashboard")
            checked: Config.dashboard.showDashboard
            onToggled: GlobalConfig.dashboard.showDashboard = checked
        }

        ToggleRow {
            text: Tr.tr("Media")
            checked: Config.dashboard.showMedia
            onToggled: GlobalConfig.dashboard.showMedia = checked
        }

        ToggleRow {
            text: Tr.tr("Performance")
            checked: Config.dashboard.showPerformance
            onToggled: GlobalConfig.dashboard.showPerformance = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Weather")
            checked: Config.dashboard.showWeather
            onToggled: GlobalConfig.dashboard.showWeather = checked
        }

        // Performance widgets
        SectionHeader {
            text: Tr.tr("Performance widgets")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Battery")
            checked: Config.dashboard.performance.showBattery
            onToggled: GlobalConfig.dashboard.performance.showBattery = checked
        }

        ToggleRow {
            text: Tr.tr("GPU")
            checked: Config.dashboard.performance.showGpu
            onToggled: GlobalConfig.dashboard.performance.showGpu = checked
        }

        ToggleRow {
            text: Tr.tr("CPU")
            checked: Config.dashboard.performance.showCpu
            onToggled: GlobalConfig.dashboard.performance.showCpu = checked
        }

        ToggleRow {
            text: Tr.tr("Memory")
            checked: Config.dashboard.performance.showMemory
            onToggled: GlobalConfig.dashboard.performance.showMemory = checked
        }

        ToggleRow {
            text: Tr.tr("Storage")
            checked: Config.dashboard.performance.showStorage
            onToggled: GlobalConfig.dashboard.performance.showStorage = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Network")
            checked: Config.dashboard.performance.showNetwork
            onToggled: GlobalConfig.dashboard.performance.showNetwork = checked
        }

        // Performance widgets (compact)
        SectionHeader {
            text: Tr.tr("Performance widgets (compact)")
        }

        ToggleRow {
            first: true
            text: Tr.tr("CPU")
            enabled: Config.dashboard.enabled && Config.dashboard.showOnHover && Config.dashboard.twoStage && Config.dashboard.showPerformance
            opacity: enabled ? 1 : 0.5
            checked: Config.dashboard.preview.showCpu
            onToggled: GlobalConfig.dashboard.preview.showCpu = checked
        }

        ToggleRow {
            text: Tr.tr("Memory")
            enabled: Config.dashboard.enabled && Config.dashboard.showOnHover && Config.dashboard.twoStage && Config.dashboard.showPerformance
            opacity: enabled ? 1 : 0.5
            checked: Config.dashboard.preview.showMemory
            onToggled: GlobalConfig.dashboard.preview.showMemory = checked
        }

        ToggleRow {
            text: Tr.tr("Battery")
            enabled: Config.dashboard.enabled && Config.dashboard.showOnHover && Config.dashboard.twoStage && Config.dashboard.showPerformance
            opacity: enabled ? 1 : 0.5
            checked: Config.dashboard.preview.showBattery
            onToggled: GlobalConfig.dashboard.preview.showBattery = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Network speed")
            subtext: Tr.tr("Show upload and download rates")
            enabled: Config.dashboard.enabled && Config.dashboard.showOnHover && Config.dashboard.twoStage && Config.dashboard.showPerformance
            opacity: enabled ? 1 : 0.5
            checked: Config.dashboard.preview.showNetwork
            onToggled: GlobalConfig.dashboard.preview.showNetwork = checked
        }

        // Behaviour
        SectionHeader {
            text: Tr.tr("Behaviour")
        }

        StepperRow {
            first: true
            last: true
            label: Tr.tr("Drag threshold")
            subtext: Tr.tr("Pixels dragged before the dashboard opens")
            value: Config.dashboard.dragThreshold
            from: 0
            to: 200
            stepSize: 5
            onMoved: v => GlobalConfig.dashboard.dragThreshold = v
        }
    }
}
