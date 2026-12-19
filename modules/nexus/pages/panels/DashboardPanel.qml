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
            settingAnchor: "dash-enabled"
            searchIcon: "toggle_on"
            text: Tr.trCtx("Enabled", "toggle label")
            checked: GlobalConfig.dashboard.enabled
            onToggled: GlobalConfig.dashboard.enabled = checked
        }

        ToggleRow {
            settingAnchor: "dash-show-on-hover"
            searchIcon: "mouse"
            text: Tr.tr("Show on hover")
            subtext: Tr.tr("Reveal when the cursor reaches the screen edge")
            checked: GlobalConfig.dashboard.showOnHover
            onToggled: GlobalConfig.dashboard.showOnHover = checked
        }

        ToggleRow {
            last: true
            settingAnchor: "dash-clock-seconds"
            searchIcon: "timer"
            text: Tr.tr("Show clock seconds")
            subtext: Tr.tr("Display seconds for the clock in the main panel")
            checked: GlobalConfig.dashboard.showClockSeconds
            onToggled: GlobalConfig.dashboard.showClockSeconds = checked
        }

        // Tabs
        SectionHeader {
            text: Tr.tr("Tabs")
        }

        ToggleRow {
            first: true
            settingAnchor: "dash-dashboard"
            searchIcon: "tab"
            text: Tr.tr("Dashboard")
            checked: GlobalConfig.dashboard.showDashboard
            onToggled: GlobalConfig.dashboard.showDashboard = checked
        }

        ToggleRow {
            settingAnchor: "dash-media"
            searchIcon: "play_circle"
            text: Tr.tr("Media")
            checked: GlobalConfig.dashboard.showMedia
            onToggled: GlobalConfig.dashboard.showMedia = checked
        }

        ToggleRow {
            settingAnchor: "dash-performance"
            searchIcon: "speed"
            text: Tr.tr("Performance")
            checked: GlobalConfig.dashboard.showPerformance
            onToggled: GlobalConfig.dashboard.showPerformance = checked
        }

        ToggleRow {
            last: true
            settingAnchor: "dash-weather"
            searchIcon: "partly_cloudy_day"
            text: Tr.tr("Weather")
            checked: GlobalConfig.dashboard.showWeather
            onToggled: GlobalConfig.dashboard.showWeather = checked
        }

        // Performance widgets
        SectionHeader {
            text: Tr.tr("Performance widgets")
        }

        ToggleRow {
            first: true
            settingAnchor: "dash-battery"
            searchIcon: "battery_full"
            text: Tr.tr("Battery")
            checked: GlobalConfig.dashboard.performance.showBattery
            onToggled: GlobalConfig.dashboard.performance.showBattery = checked
        }

        ToggleRow {
            settingAnchor: "dash-gpu"
            searchIcon: "developer_board"
            text: Tr.tr("GPU")
            checked: GlobalConfig.dashboard.performance.showGpu
            onToggled: GlobalConfig.dashboard.performance.showGpu = checked
        }

        ToggleRow {
            settingAnchor: "dash-cpu"
            searchIcon: "memory"
            text: Tr.tr("CPU")
            checked: GlobalConfig.dashboard.performance.showCpu
            onToggled: GlobalConfig.dashboard.performance.showCpu = checked
        }

        ToggleRow {
            settingAnchor: "dash-memory"
            searchIcon: "memory_alt"
            text: Tr.tr("Memory")
            checked: GlobalConfig.dashboard.performance.showMemory
            onToggled: GlobalConfig.dashboard.performance.showMemory = checked
        }

        ToggleRow {
            settingAnchor: "dash-storage"
            searchIcon: "hard_drive"
            text: Tr.tr("Storage")
            checked: GlobalConfig.dashboard.performance.showStorage
            onToggled: GlobalConfig.dashboard.performance.showStorage = checked
        }

        ToggleRow {
            last: true
            settingAnchor: "dash-network"
            searchIcon: "network_check"
            text: Tr.tr("Network")
            checked: GlobalConfig.dashboard.performance.showNetwork
            onToggled: GlobalConfig.dashboard.performance.showNetwork = checked
        }

        // Behaviour
        SectionHeader {
            text: Tr.tr("Behaviour")
        }

        StepperRow {
            first: true
            last: true
            settingAnchor: "dash-drag-threshold"
            searchIcon: "drag_pan"
            label: Tr.tr("Drag threshold")
            subtext: Tr.tr("Pixels dragged before the dashboard opens")
            value: GlobalConfig.dashboard.dragThreshold
            from: 0
            to: 200
            stepSize: 5
            onMoved: v => GlobalConfig.dashboard.dragThreshold = v
        }
    }
}
