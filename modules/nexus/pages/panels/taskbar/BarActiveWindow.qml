pragma ComponentBehavior: Bound

import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Active window")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        ToggleRow {
            first: true
            settingAnchor: "bar-aw-compact"
            searchIcon: "compress"
            text: Tr.trCtx("Compact", "taskbar active window layout")
            checked: GlobalConfig.bar.activeWindow.compact
            onToggled: GlobalConfig.bar.activeWindow.compact = checked
        }

        ToggleRow {
            settingAnchor: "bar-aw-inverted"
            searchIcon: "invert_colors"
            text: Tr.trCtx("Inverted", "taskbar active window: swap the title and class order")
            checked: GlobalConfig.bar.activeWindow.inverted
            onToggled: GlobalConfig.bar.activeWindow.inverted = checked
        }

        ToggleRow {
            settingAnchor: "bar-aw-show-on-hover"
            searchIcon: "mouse"
            text: Tr.tr("Show on hover")
            subtext: Tr.tr("Only show the active window title while hovering")
            checked: GlobalConfig.bar.activeWindow.showOnHover
            onToggled: GlobalConfig.bar.activeWindow.showOnHover = checked
        }

        ToggleRow {
            last: true
            settingAnchor: "bar-aw-popout-on-hover"
            searchIcon: "open_in_new"
            text: Tr.tr("Popout on hover")
            subtext: Tr.tr("Show a window details popout when hovering")
            checked: GlobalConfig.bar.popouts.activeWindow
            onToggled: GlobalConfig.bar.popouts.activeWindow = checked
        }
    }
}
