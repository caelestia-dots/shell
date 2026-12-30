import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Mpris
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils

Item {
    id: root

    required property ScreenState screenState

    Loader {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.bottomMargin: buttons.height + Tokens.spacing.medium

        opacity: root.screenState.showLyrics ? 1 : 0
        active: opacity > 0
        enabled: root.screenState.showLyrics

        sourceComponent: ColumnLayout {
            spacing: Tokens.spacing.medium

            RowLayout {
                Layout.bottomMargin: -Tokens.spacing.medium
                spacing: Tokens.spacing.medium
                z: 1

                MaterialIcon {
                    Layout.topMargin: Math.round(fontInfo.pointSize * 0.12)
                    text: "lyrics"
                    fontStyle: Tokens.font.icon.medium
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Lyrics")
                    font: Tokens.font.title.medium
                }

                LyricsInfo {}
            }

            LyricList {
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }

    Loader {
        anchors.fill: parent
        anchors.leftMargin: Tokens.padding.medium
        anchors.bottomMargin: buttons.height + Tokens.spacing.medium

        opacity: root.screenState.showLyrics ? 0 : 1
        active: opacity > 0

        sourceComponent: AnimatedImage {
            playing: Players.active?.isPlaying ?? false
            speed: Audio.beatTracker.bpm / Config.general.mediaGifSpeedAdjustment
            source: Paths.absolutePath(Config.paths.mediaGif)
            asynchronous: true
            fillMode: AnimatedImage.PreserveAspectFit
        }

        Behavior on opacity {
            Anim {
                type: Anim.SlowEffects
            }
        }
    }

    RowLayout {
        id: buttons

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        anchors.leftMargin: Tokens.padding.medium

        IconTextButton {
            id: playerSelect

            Layout.fillWidth: true

            type: TextButton.Tonal
            checked: playerMenu.expanded
            disabled: !Players.list.length
            icon: playerMenu.active?.activeIcon ?? "music_off"
            text: playerMenu.active?.activeText ?? Tr.trCtx("No players", "no media players active")
            onClicked: playerMenu.expanded = !playerMenu.expanded

            label.Layout.maximumWidth: playerSelect.width - playerSelect.iconLabel.implicitWidth - playerSelect.spacing - playerSelect.horizontalPadding * 2

            iconLabel.animate: true
            iconLabel.fill: 1
            label.animate: true
            label.elide: Text.ElideRight
        }

        IconButton {
            Layout.preferredHeight: playerSelect.height
            Layout.preferredWidth: playerSelect.height

            type: IconButton.Tonal
            icon: "lyrics"
            checked: root.screenState.showLyrics
            onClicked: root.screenState.showLyrics = !root.screenState.showLyrics
        }
    }

    Menu {
        id: playerMenu

        attachTo: playerSelect
        attachSideY: Menu.Top
        thisSideY: Menu.Bottom
        marginY: -Tokens.spacing.small

        items: playerList.instances
        active: items.find(m => m.modelData === Players.active) ?? items[0] ?? null
        onItemSelected: item => Players.manualActive = (item as PlayerItem).modelData
    }

    Variants {
        id: playerList

        model: Players.list

        PlayerItem {}
    }

    component PlayerItem: MenuItem {
        required property MprisPlayer modelData

        icon: modelData === Players.active ? "check" : ""
        text: Players.getIdentity(modelData)
        activeIcon: "animated_images"
    }
}
