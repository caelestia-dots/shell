pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Launcher")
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
            checked: Config.launcher.enabled
            onToggled: GlobalConfig.launcher.enabled = checked
        }

        ToggleRow {
            text: Tr.tr("Show on hover")
            subtext: Tr.tr("Reveal when the cursor reaches the screen edge")
            checked: Config.launcher.showOnHover
            onToggled: GlobalConfig.launcher.showOnHover = checked
        }

        TextFieldRow {
            id: prefixRow

            last: true
            label: Tr.tr("Action prefix")
            subtext: Tr.tr("Prefix used to run actions in the launcher")
            errorText: Tr.tr("Choose a punctuation mark different from the other prefix")
            value: GlobalConfig.launcher.actionPrefix === ">" ? "" : GlobalConfig.launcher.actionPrefix // TODO: replace with empty only when not loaded once loaded state is exposed
            placeholderText: ">"
            maximumLength: 1
            smallField: true
            field.emptyIsValid: false
            validate: value => (!value || /^[^a-zA-Z0-9\s]$/.test(value)) && (value || ">") !== GlobalConfig.launcher.menu.prefix
            onEditingFinished: value => {
                if (!field.valid)
                    return;
                /// TODO: replace with GlobalConfig.launcher.resetOption("actionPrefix") on empty commit when reset is fixed
                GlobalConfig.launcher.actionPrefix = value || ">";
                if (GlobalConfig.launcher.actionPrefix === ">")
                    clear();
            }
        }

        // Display
        SectionHeader {
            text: Tr.tr("Display")
        }

        StepperRow {
            first: true
            label: Tr.tr("Max items shown")
            value: Config.launcher.maxShown
            from: 1
            to: 20
            stepSize: 1
            onMoved: v => GlobalConfig.launcher.maxShown = v
        }

        StepperRow {
            label: Tr.tr("Max wallpapers")
            value: Config.launcher.maxWallpapers
            from: 1
            to: 30
            stepSize: 1
            onMoved: v => GlobalConfig.launcher.maxWallpapers = v
        }

        StepperRow {
            label: Tr.tr("Drag threshold")
            subtext: Tr.tr("Pixels dragged before the launcher opens")
            value: Config.launcher.dragThreshold
            from: 0
            to: 200
            stepSize: 5
            onMoved: v => GlobalConfig.launcher.dragThreshold = v
        }

        ToggleRow {
            last: true
            text: Tr.tr("Hide unsupported emojis")
            subtext: Tr.tr("Hide emojis that your fonts can't render")
            checked: GlobalConfig.launcher.picker.hideUnsupported
            onToggled: GlobalConfig.launcher.picker.hideUnsupported = checked
        }

        // Behaviour
        SectionHeader {
            text: Tr.tr("Behaviour")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Vim keybinds")
            subtext: Tr.tr("Navigate results with Ctrl+hjkl")
            checked: GlobalConfig.launcher.vimKeybinds
            onToggled: GlobalConfig.launcher.vimKeybinds = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Enable dangerous actions")
            subtext: Tr.tr("Allow actions that shut down or log out")
            checked: GlobalConfig.launcher.enableDangerousActions
            onToggled: GlobalConfig.launcher.enableDangerousActions = checked
        }

        // Menu
        SectionHeader {
            text: Tr.tr("Menu")
        }

        ToggleRow {
            first: true
            text: Tr.trCtx("Enabled", "toggle label")
            subtext: Tr.tr("Enable the hierarchical system menu in the launcher")
            checked: GlobalConfig.launcher.menu.enabled
            onToggled: GlobalConfig.launcher.menu.enabled = checked
        }

        ToggleRow {
            text: Tr.tr("Default view")
            subtext: Tr.tr("Open the menu instead of the app list by default")
            checked: GlobalConfig.launcher.menu.defaultView
            onToggled: GlobalConfig.launcher.menu.defaultView = checked
        }

        TextFieldRow {
            id: menuPrefixRow

            last: true
            label: Tr.tr("Menu prefix")
            subtext: Tr.tr("Prefix used to open the menu when apps are the default view")
            errorText: Tr.tr("Choose a punctuation mark different from the other prefix")
            value: GlobalConfig.launcher.menu.prefix === ":" ? "" : GlobalConfig.launcher.menu.prefix
            placeholderText: ":"
            maximumLength: 1
            smallField: true
            field.emptyIsValid: false
            validate: value => (!value || /^[^a-zA-Z0-9\s]$/.test(value)) && (value || ":") !== GlobalConfig.launcher.actionPrefix
            onEditingFinished: value => {
                if (!field.valid)
                    return;
                GlobalConfig.launcher.menu.prefix = value || ":";
                if (GlobalConfig.launcher.menu.prefix === ":")
                    clear();
            }
        }

        // Fuzzy search
        SectionHeader {
            text: Tr.tr("Fuzzy search")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Apps")
            checked: GlobalConfig.launcher.useFuzzy.apps
            onToggled: GlobalConfig.launcher.useFuzzy.apps = checked
        }

        ToggleRow {
            text: Tr.tr("Actions")
            checked: GlobalConfig.launcher.useFuzzy.actions
            onToggled: GlobalConfig.launcher.useFuzzy.actions = checked
        }

        ToggleRow {
            text: Tr.tr("Schemes")
            checked: GlobalConfig.launcher.useFuzzy.schemes
            onToggled: GlobalConfig.launcher.useFuzzy.schemes = checked
        }

        ToggleRow {
            text: Tr.tr("Wallpapers")
            checked: GlobalConfig.launcher.useFuzzy.wallpapers
            onToggled: GlobalConfig.launcher.useFuzzy.wallpapers = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Pickers")
            subtext: Tr.tr("Emoji, kaomoji and symbols")
            checked: GlobalConfig.launcher.useFuzzy.pickers
            onToggled: GlobalConfig.launcher.useFuzzy.pickers = checked
        }
    }
}
