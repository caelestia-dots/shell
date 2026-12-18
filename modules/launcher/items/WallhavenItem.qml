pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property var model
    required property int index
    required property ScreenState screenState
    property bool isCurrent: GridView.isCurrentItem

    signal previewRequested(var item, int itemIndex)

    readonly property var itemData: Wallhaven.getItem(index) ?? model
    readonly property bool downloading: Wallhaven.isDownloading(itemData?.id ?? "")
    readonly property bool downloaded: Wallhaven.isDownloaded(itemData)

    ClipRect {
        id: card

        anchors.fill: parent
        anchors.margins: Tokens.spacing.small / 2
        radius: Tokens.rounding.large
        color: Colours.tPalette.m3surfaceContainer

        StyledRect {
            anchors.fill: parent
            z: 10
            radius: card.radius
            color: "transparent"
            border.width: root.isCurrent ? 2 : 0
            border.color: Colours.palette.m3primary
        }

        StateLayer {
            radius: card.radius
            onClicked: root.previewRequested(root.itemData, root.index)
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            Item {
                id: thumbContainer

                Layout.fillWidth: true
                Layout.fillHeight: true

                MaterialIcon {
                    anchors.centerIn: parent
                    text: thumb.status === Image.Error ? "broken_image" : "image"
                    color: Colours.tPalette.m3outline
                    fontStyle: Tokens.font.icon.builders.extraLarge.scale(1.5).weight(Font.DemiBold).build()
                    visible: thumb.status !== Image.Ready
                }

                Image {
                    id: thumb

                    anchors.fill: parent
                    asynchronous: true
                    cache: true
                    fillMode: Image.PreserveAspectCrop
                    source: root.itemData?.thumbLarge ?? root.itemData?.thumbSmall ?? ""
                    sourceSize: {
                        const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
                        return Qt.size(Math.max(1, Math.ceil(width * dpr)), Math.max(1, Math.ceil(height * dpr)));
                    }
                    opacity: status === Image.Ready ? 1 : 0

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }
                }

                StyledRect {
                    id: purityBadge

                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: Tokens.padding.small

                    radius: Tokens.rounding.small
                    implicitWidth: purityText.implicitWidth + Tokens.padding.small * 2
                    implicitHeight: purityText.implicitHeight + Tokens.padding.extraSmall * 2
                    color: {
                        const p = root.itemData?.purity ?? "sfw";
                        if (p === "nsfw")
                            return Colours.palette.m3errorContainer;
                        if (p === "sketchy")
                            return Colours.palette.m3tertiaryContainer;
                        return Colours.palette.m3secondaryContainer;
                    }

                    StyledText {
                        id: purityText

                        anchors.centerIn: parent
                        text: (root.itemData?.purity ?? "sfw").toUpperCase()
                        font: Tokens.font.label.small
                        color: {
                            const p = root.itemData?.purity ?? "sfw";
                            if (p === "nsfw")
                                return Colours.palette.m3onErrorContainer;
                            if (p === "sketchy")
                                return Colours.palette.m3onTertiaryContainer;
                            return Colours.palette.m3onSecondaryContainer;
                        }
                    }
                }

                StyledRect {
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: Tokens.padding.small

                    radius: Tokens.rounding.full
                    color: Colours.layer(Colours.palette.m3surfaceContainer, 1)
                    implicitWidth: actionBtn.implicitWidth
                    implicitHeight: actionBtn.implicitHeight

                    IconButton {
                        id: actionBtn

                        anchors.centerIn: parent
                        type: root.downloaded ? IconButton.Filled : IconButton.Tonal
                        radius: Tokens.rounding.full
                        icon: root.downloaded ? "check" : "download"
                        disabled: root.downloading
                        opacity: root.downloading ? 0 : 1
                        onClicked: {
                            if (root.downloaded) {
                                Wallpapers.setWallpaper(Wallhaven.localPathFor(root.itemData));
                                root.screenState.launcher = false;
                            } else {
                                Wallhaven.download(root.itemData, false);
                            }
                        }
                    }

                    Loader {
                        anchors.centerIn: parent
                        active: root.downloading

                        sourceComponent: LoadingIndicator {
                            implicitSize: actionBtn.implicitHeight - Tokens.padding.extraSmall * 2
                            animated: true
                        }
                    }
                }
            }

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: infoCol.implicitHeight + Tokens.padding.small * 2
                color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 1)

                ColumnLayout {
                    id: infoCol

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.small
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.extraSmall

                        StyledText {
                            Layout.fillWidth: true
                            text: root.itemData?.resolution ?? ""
                            font: Tokens.font.label.medium
                            color: Colours.palette.m3onSurface
                            elide: Text.ElideRight
                        }

                        StyledText {
                            text: root.itemData?.fileType ?? ""
                            font: Tokens.font.label.small
                            color: Colours.palette.m3primary
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: {
                            const cat = root.itemData?.category ?? "";
                            const size = root.itemData?.fileSizeText ?? "";
                            return size ? `${cat} • ${size}` : cat;
                        }
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
