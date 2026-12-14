pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.utils
import qs.modules.launcher.services

Item {
    id: root

    required property var content
    required property ScreenState screenState
    required property var panels
    required property real maxHeight
    required property SearchBar search
    required property int padding
    required property int rounding

    readonly property LauncherNavigation navigation: screenState.navigation
    readonly property bool showWallpapers: navigation.view === "wallpapers"
    readonly property bool showPicker: navigation.view === "picker"
    readonly property var picker: showPicker ? Pickers.all.find(source => source.mode === root.navigation.action) : null
    readonly property bool showClipboard: navigation.view === "clipboard"
    readonly property bool showPreview: showClipboard && GlobalConfig.launcher.clipboard.showPreview
    readonly property bool showMenu: navigation.view === "menu"
    readonly property string hintText: {
        if (showMenu)
            return Tr.tr("Search menu…");
        if (GlobalConfig.launcher.menu.enabled && GlobalConfig.launcher.menu.prefix !== "")
            return Tr.tr("Type \"%1\" for commands or \"%2\" for menu").arg(GlobalConfig.launcher.actionPrefix).arg(GlobalConfig.launcher.menu.prefix);
        return Tr.tr("Type \"%1\" for commands").arg(GlobalConfig.launcher.actionPrefix);
    }
    readonly property var currentList: {
        switch (root.state) {
        case "menu":
            return menuList.item;
        case "wallpapers":
            return wallpaperList.item;
        case "picker":
            return pickerList.item;
        case "clipboard":
            return clipboardList.item;
        default:
            return appList.item;
        }
    }

    property string animState: navigation.view

    // Kept so the picker doesn't lose its source while fading out
    property var lastPicker

    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom

    clip: true
    state: animState

    onPickerChanged: {
        if (picker)
            lastPicker = picker;
    }

    states: [
        State {
            name: "menu"

            PropertyChanges {
                root.implicitWidth: root.Tokens.sizes.launcher.itemWidth
                root.implicitHeight: Math.min(root.maxHeight, menuList.implicitHeight > 0 ? menuList.implicitHeight : empty.implicitHeight)
                menuList.active: true
            }

            AnchorChanges {
                anchors.left: root.parent.left
                anchors.right: root.parent.right
            }
        },
        State {
            name: "apps"

            PropertyChanges {
                root.implicitWidth: root.Tokens.sizes.launcher.itemWidth
                root.implicitHeight: Math.min(root.maxHeight, appList.implicitHeight > 0 ? appList.implicitHeight : empty.implicitHeight)
                appList.active: true
            }

            AnchorChanges {
                anchors.left: root.parent.left
                anchors.right: root.parent.right
            }
        },
        State {
            name: "picker"

            PropertyChanges {
                root.implicitWidth: root.Tokens.sizes.launcher.itemWidth
                root.implicitHeight: Math.min(root.maxHeight, pickerList.implicitHeight > 0 ? pickerList.implicitHeight : empty.implicitHeight)
                pickerList.active: true
            }

            AnchorChanges {
                anchors.left: root.parent.left
                anchors.right: root.parent.right
            }
        },
        State {
            name: "clipboard"

            PropertyChanges {
                root.implicitWidth: root.Tokens.sizes.launcher.itemWidth
                root.implicitHeight: Math.min(root.maxHeight, clipboardList.implicitHeight > 0 ? clipboardList.implicitHeight : empty.implicitHeight)
                clipboardList.active: true
            }

            AnchorChanges {
                anchors.left: root.parent.left
                anchors.right: root.parent.right
            }
        },
        State {
            name: "wallpapers"

            PropertyChanges {
                root.implicitWidth: Math.max(root.Tokens.sizes.launcher.itemWidth * 1.2, wallpaperList.implicitWidth)
                root.implicitHeight: root.Tokens.sizes.launcher.wallpaperHeight
                wallpaperList.active: true
            }
        }
    ]

    Behavior on animState {
        SequentialAnimation {
            Anim {
                target: root
                property: "opacity"
                from: 1
                to: 0
                type: Anim.DefaultEffects
            }
            PropertyAction {}
            Anim {
                target: root
                property: "opacity"
                from: 0
                to: 1
                type: Anim.DefaultEffects
            }
        }
    }

    Loader {
        id: menuList

        active: false

        anchors.fill: parent

        sourceComponent: MenuList {
            objectName: "launcherMenuList"

            screenState: root.screenState
        }
    }

    Loader {
        id: appList

        active: false

        anchors.fill: parent

        sourceComponent: AppList {
            objectName: "launcherAppList"

            search: root.search
            screenState: root.screenState
        }
    }

    Loader {
        id: pickerList

        active: false

        anchors.fill: parent

        sourceComponent: PickerList {
            objectName: "launcherPickerList"

            search: root.search
            screenState: root.screenState
            source: root.picker ?? root.lastPicker
        }
    }

    Loader {
        id: clipboardList

        active: false

        anchors.fill: parent

        sourceComponent: ClipboardList {
            objectName: "launcherClipboardList"

            search: root.search
            screenState: root.screenState
        }
    }

    Loader {
        id: wallpaperList

        asynchronous: true
        active: false

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter

        sourceComponent: WallpaperList {
            objectName: "launcherWallpaperList"

            search: root.search
            screenState: root.screenState
            panels: root.panels
            content: root.content
        }
    }

    Row {
        id: empty

        readonly property var message: {
            const retry = Tr.tr("Try searching for something else");
            const noResults = Tr.tr("No results");
            switch (root.state) {
            case "wallpapers":
                return {
                    icon: "wallpaper_slideshow",
                    title: Tr.tr("No wallpapers found"),
                    subtitle: Wallpapers.model.entries.length ? retry : Tr.tr("Try putting some wallpapers in %1").arg(Paths.shortenHome(LibConfig.wallpapersDir))
                };
            case "menu":
                if (MenuService.error)
                    return {
                        icon: "error",
                        title: Tr.tr("Menu definition error"),
                        subtitle: MenuService.error
                    };
                return {
                    icon: "menu_open",
                    title: Tr.tr("No matching entries"),
                    subtitle: retry
                };
            }
            return {
                icon: "manage_search",
                title: noResults,
                subtitle: retry
            };
        }

        readonly property bool shown: !root.showClipboard && !root.showPicker && root.currentList?.count === 0

        opacity: shown ? 1 : 0
        scale: shown ? 1 : 0.5

        spacing: Tokens.spacing.medium
        padding: Tokens.padding.large

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter

        MaterialIcon {
            text: empty.message.icon
            color: Colours.palette.onSurfaceVariant
            fontStyle: Tokens.font.icon.extraLarge

            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                text: empty.message.title
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.body.builders.large.weight(Font.Medium).build()
            }

            StyledText {
                text: empty.message.subtitle
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.body.medium
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on scale {
            Anim {}
        }
    }

    Behavior on implicitWidth {
        enabled: root.screenState.launcher

        Anim {}
    }

    Behavior on implicitHeight {
        enabled: root.screenState.launcher

        Anim {}
    }
}
