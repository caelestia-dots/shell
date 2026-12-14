pragma ComponentBehavior: Bound

import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Clock")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        ToggleRow {
            first: true
            settingAnchor: "bar-clock-background"
            searchIcon: "format_color_fill"
            text: Tr.trCtx("Background", "taskbar clock: draw a background behind the clock")
            checked: GlobalConfig.bar.clock.background
            onToggled: GlobalConfig.bar.clock.background = checked
        }

        ToggleRow {
            settingAnchor: "bar-clock-show-date"
            searchIcon: "calendar_month"
            text: Tr.tr("Show date")
            checked: GlobalConfig.bar.clock.showDate
            onToggled: GlobalConfig.bar.clock.showDate = checked
        }

        ToggleRow {
            settingAnchor: "bar-clock-show-icon"
            searchIcon: "visibility"
            text: Tr.tr("Show icon")
            checked: GlobalConfig.bar.clock.showIcon
            onToggled: GlobalConfig.bar.clock.showIcon = checked
        }

        ToggleRow {
            last: true
            settingAnchor: "bar-clock-show-seconds"
            searchIcon: "timer"
            text: Tr.tr("Show seconds")
            checked: GlobalConfig.bar.clock.showSeconds
            onToggled: GlobalConfig.bar.clock.showSeconds = checked
        }
    }
}
