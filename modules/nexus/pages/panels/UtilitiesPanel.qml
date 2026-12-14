pragma ComponentBehavior: Bound

import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    function isToggleOn(id: string): bool {
        const item = GlobalConfig.utilities.quickToggles.values.find(t => t.id === id);
        return item?.enabled ?? false;
    }

    function setToggleOn(id: string, on: bool): void {
        const list = GlobalConfig.utilities.quickToggles;
        for (let i = 0; i < list.count; i++) {
            const item = list.at(i);
            if (item.id === id) {
                item.enabled = on;
                return;
            }
        }
        list.insert({
            id,
            enabled: on
        });
    }

    title: Tr.tr("Utilities")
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
            last: true
            settingAnchor: "utilities-enabled"
            searchIcon: "toggle_on"
            text: Tr.trCtx("Enabled", "toggle label")
            subtext: Tr.tr("Show the utilities panel")
            checked: GlobalConfig.utilities.enabled
            onToggled: GlobalConfig.utilities.enabled = checked
        }

        ToggleRow {
            last: true
            settingAnchor: "utilities-show-on-hover"
            searchIcon: "mouse"
            text: Tr.tr("Show on hover")
            subtext: Tr.tr("Reveal when the cursor reaches the screen edge")
            checked: GlobalConfig.utilities.showOnHover
            onToggled: GlobalConfig.utilities.showOnHover = checked
        }

        // Cards
        SectionHeader {
            text: Tr.tr("Cards")
        }

        ToggleRow {
            first: true
            settingAnchor: "utilities-keep-awake"
            searchIcon: "coffee"
            text: Tr.tr("Keep awake")
            subtext: Tr.tr("Show the idle inhibitor card")
            checked: GlobalConfig.utilities.cards.keepAwake
            onToggled: GlobalConfig.utilities.cards.keepAwake = checked
        }

        ToggleRow {
            settingAnchor: "utilities-screen-recorder"
            searchIcon: "screen_record"
            text: Tr.tr("Screen recorder")
            subtext: Tr.tr("Show the screen recorder card")
            checked: GlobalConfig.utilities.cards.recorder
            onToggled: GlobalConfig.utilities.cards.recorder = checked
        }

        ToggleRow {
            last: true
            settingAnchor: "utilities-quick-toggles"
            searchIcon: "tune"
            text: Tr.tr("Quick toggles")
            subtext: Tr.tr("Show the quick toggles card")
            checked: GlobalConfig.utilities.cards.quickToggles
            onToggled: GlobalConfig.utilities.cards.quickToggles = checked
        }

        // Quick toggles
        SectionHeader {
            text: Tr.tr("Quick toggles")
        }

        ToggleRow {
            first: true
            settingAnchor: "utilities-wi-fi"
            searchIcon: "wifi"
            text: Tr.tr("Wi-Fi")
            subtext: Tr.tr("Toggle wireless networking")
            disabled: !GlobalConfig.utilities.cards.quickToggles
            checked: root.isToggleOn("wifi")
            onToggled: root.setToggleOn("wifi", checked)
        }

        ToggleRow {
            settingAnchor: "utilities-bluetooth"
            searchIcon: "bluetooth"
            text: Tr.tr("Bluetooth")
            subtext: Tr.tr("Toggle the Bluetooth adapter")
            disabled: !GlobalConfig.utilities.cards.quickToggles
            checked: root.isToggleOn("bluetooth")
            onToggled: root.setToggleOn("bluetooth", checked)
        }

        ToggleRow {
            settingAnchor: "utilities-microphone"
            searchIcon: "mic"
            text: Tr.tr("Microphone")
            subtext: Tr.tr("Mute or unmute the default source")
            disabled: !GlobalConfig.utilities.cards.quickToggles
            checked: root.isToggleOn("mic")
            onToggled: root.setToggleOn("mic", checked)
        }

        ToggleRow {
            settingAnchor: "utilities-settings"
            searchIcon: "settings"
            text: Tr.tr("Settings")
            subtext: Tr.tr("Open the settings window")
            disabled: !GlobalConfig.utilities.cards.quickToggles
            checked: root.isToggleOn("settings")
            onToggled: root.setToggleOn("settings", checked)
        }

        ToggleRow {
            settingAnchor: "utilities-game-mode"
            searchIcon: "sports_esports"
            text: Tr.tr("Game mode")
            subtext: Tr.tr("Toggle game mode")
            disabled: !GlobalConfig.utilities.cards.quickToggles
            checked: root.isToggleOn("gameMode")
            onToggled: root.setToggleOn("gameMode", checked)
        }

        ToggleRow {
            settingAnchor: "utilities-live-wallpaper"
            searchIcon: "wallpaper"
            text: Tr.tr("Live wallpaper")
            subtext: Tr.tr("Play or pause the live wallpaper")
            disabled: !GlobalConfig.utilities.cards.quickToggles
            checked: root.isToggleOn("wallpaperPlaying")
            onToggled: root.setToggleOn("wallpaperPlaying", checked)
        }

        ToggleRow {
            settingAnchor: "utilities-do-not-disturb"
            searchIcon: "do_not_disturb_on"
            text: Tr.tr("Do not disturb")
            subtext: Tr.tr("Silence notifications")
            disabled: !GlobalConfig.utilities.cards.quickToggles
            checked: root.isToggleOn("dnd")
            onToggled: root.setToggleOn("dnd", checked)
        }

        ToggleRow {
            last: true
            settingAnchor: "utilities-vpn"
            searchIcon: "vpn_key"
            text: Tr.tr("VPN")
            subtext: Tr.tr("Connect or disconnect the VPN")
            disabled: !GlobalConfig.utilities.cards.quickToggles
            checked: root.isToggleOn("vpn")
            onToggled: root.setToggleOn("vpn", checked)
        }
    }
}
