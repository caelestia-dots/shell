import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Panels")

    // These summaries describe the global layer edited by the panel settings pages.
    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        NavRow {
            first: true
            icon: "dashboard"
            settingAnchor: "panels-dashboard"
            text: Tr.tr("Dashboard")
            subtext: GlobalConfig.dashboard.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.openSubPage(1)
        }

        NavRow {
            icon: "dock_to_bottom"
            settingAnchor: "panels-taskbar"
            text: Tr.tr("Taskbar")
            subtext: GlobalConfig.bar.persistent ? Tr.tr("Always visible") : GlobalConfig.bar.showOnHover ? Tr.tr("Reveal on hover") : Tr.tr("Reveal on drag")
            onClicked: root.openSubPage(2)
        }

        NavRow {
            icon: "apps"
            settingAnchor: "panels-launcher"
            text: Tr.tr("Launcher")
            subtext: GlobalConfig.launcher.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.openSubPage(3)
        }

        NavRow {
            icon: "dock_to_right"
            settingAnchor: "panels-sidebar"
            text: Tr.tr("Sidebar")
            subtext: GlobalConfig.sidebar.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.openSubPage(4)
        }

        NavRow {
            icon: "construction"
            settingAnchor: "panels-utilities"
            text: Tr.tr("Utilities")
            subtext: GlobalConfig.utilities.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.openSubPage(5)
        }

        NavRow {
            last: true
            icon: "tune"
            settingAnchor: "panels-osd"
            text: Tr.tr("OSD")
            subtext: GlobalConfig.osd.enabled ? Tr.trCtx("Enabled", "panel status") : Tr.trCtx("Disabled", "panel status")
            onClicked: root.openSubPage(6)
        }
    }
}
