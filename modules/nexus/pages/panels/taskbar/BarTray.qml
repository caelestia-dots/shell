pragma ComponentBehavior: Bound

import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Tray")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        ToggleRow {
            first: true
            settingAnchor: "bar-tray-background"
            searchIcon: "format_color_fill"
            text: Tr.trCtx("Background", "taskbar tray: draw a background behind the tray")
            checked: GlobalConfig.bar.tray.background
            onToggled: GlobalConfig.bar.tray.background = checked
        }

        ToggleRow {
            settingAnchor: "bar-tray-recolour-icons"
            searchIcon: "format_paint"
            // TRANSLATORS: tint system tray icons with the theme accent colour
            text: Tr.tr("Recolour icons")
            checked: GlobalConfig.bar.tray.recolour
            onToggled: GlobalConfig.bar.tray.recolour = checked
        }

        ToggleRow {
            settingAnchor: "bar-tray-compact"
            searchIcon: "compress"
            text: Tr.trCtx("Compact", "taskbar tray layout")
            checked: GlobalConfig.bar.tray.compact
            onToggled: GlobalConfig.bar.tray.compact = checked
        }

        ToggleRow {
            last: true
            settingAnchor: "bar-tray-popout-on-hover"
            searchIcon: "open_in_new"
            text: Tr.tr("Popout on hover")
            subtext: Tr.tr("Show the tray menu popout when hovering")
            checked: GlobalConfig.bar.popouts.tray
            onToggled: GlobalConfig.bar.popouts.tray = checked
        }
    }
}
