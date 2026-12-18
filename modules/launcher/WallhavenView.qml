pragma ComponentBehavior: Bound

import "items"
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

    required property SearchBar search
    required property ScreenState screenState
    required property var panels
    required property var content
    required property real maxHeight

    property var previewItem: null
    readonly property bool hasPreview: previewItem !== null
    readonly property var sortingOptions: [
        { id: "toplist", label: Tr.tr("Toplist") },
        { id: "date_added", label: Tr.tr("Latest") },
        { id: "relevance", label: Tr.tr("Relevance") },
        { id: "random", label: Tr.tr("Random") }
    ]

    readonly property real availableWidth: {
        const screen = (QsWindow.window as QsWindow)?.screen;
        if (!screen)
            return Tokens.sizes.launcher.itemWidth * 1.5;

        const barMargins = Math.max(Config.border.thickness, panels.bar.implicitWidth);
        let outerMargins = 0;
        if (panels.popouts.hasCurrent && panels.popouts.currentCenter + panels.popouts.nonAnimHeight / 2 > screen.height - content.implicitHeight - Config.border.thickness * 2)
            outerMargins = panels.popouts.nonAnimWidth;
        if ((screenState.utilities || screenState.sidebar) && panels.utilities.implicitWidth > outerMargins)
            outerMargins = panels.utilities.implicitWidth;

        const maxW = screen.width - Config.border.rounding * 4 - (barMargins + outerMargins) * 2;
        return Math.max(Tokens.sizes.launcher.itemWidth, maxW);
    }

    implicitWidth: Math.min(availableWidth, Math.max(Tokens.sizes.launcher.itemWidth * 1.4, 920))
    implicitHeight: Math.min(maxHeight, Math.max(Tokens.sizes.launcher.wallpaperHeight * 1.5, 540))

    function extractQuery(): string {
        const prefix = `${GlobalConfig.launcher.actionPrefix}wallhaven`;
        const text = search.text;
        if (!text.startsWith(prefix))
            return "";
        return text.slice(prefix.length).trim();
    }

    function exitWallhaven(): void {
        previewItem = null;
        search.text = "";
        search.forceActiveFocus();
    }

    function closePreview(): void {
        previewItem = null;
    }

    function cycleSorting(step: int): void {
        const currentIdx = sortingOptions.findIndex(opt => opt.id === Wallhaven.sorting);
        const baseIdx = currentIdx >= 0 ? currentIdx : 0;
        const nextIdx = (baseIdx + step + sortingOptions.length) % sortingOptions.length;
        Wallhaven.sorting = sortingOptions[nextIdx].id;
        Wallhaven.search(extractQuery(), true);
    }

    function moveLeft(): void {
        if (!hasPreview && grid.count > 0)
            grid.moveCurrentIndexLeft();
    }

    function moveRight(): void {
        if (!hasPreview && grid.count > 0)
            grid.moveCurrentIndexRight();
    }

    function moveUp(): void {
        if (!hasPreview && grid.count > 0)
            grid.moveCurrentIndexUp();
    }

    function moveDown(): void {
        if (!hasPreview && grid.count > 0)
            grid.moveCurrentIndexDown();
    }

    function handleAccept(): void {
        if (hasPreview) {
            if (Wallhaven.isDownloaded(previewItem)) {
                Wallpapers.setWallpaper(Wallhaven.localPathFor(previewItem));
                screenState.launcher = false;
            } else if (!Wallhaven.isDownloading(previewItem.id)) {
                Wallhaven.download(previewItem, true);
            }
            return;
        }

        if (searchTimer.running) {
            searchTimer.stop();
            Wallhaven.search(extractQuery(), true);
            return;
        }

        const selected = Wallhaven.getItem(grid.currentIndex);
        if (selected)
            previewItem = selected;
    }

    Component.onCompleted: {
        Wallhaven.search(extractQuery(), true);
    }

    Timer {
        id: searchTimer

        interval: 400
        repeat: false
        onTriggered: Wallhaven.search(root.extractQuery(), true)
    }

    Connections {
        function onTextChanged(): void {
            const prefix = `${GlobalConfig.launcher.actionPrefix}wallhaven`;
            if (root.search.text === prefix || root.search.text.startsWith(`${prefix} `))
                searchTimer.restart();
        }

        target: root.search
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.small
        spacing: Tokens.spacing.small

        // Header bar
        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            IconButton {
                icon: "arrow_back"
                type: IconButton.Tonal
                radius: Tokens.rounding.full
                onClicked: root.exitWallhaven()
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    text: "Wallhaven"
                    font: Tokens.font.title.small
                    color: Colours.palette.m3onSurface
                }

                StyledText {
                    text: {
                        if (Wallhaven.loading && Wallhaven.resultsModel.count === 0)
                            return Tr.tr("Searching…");
                        if (Wallhaven.totalResults > 0)
                            return Tr.tr("%1 wallpapers • Page %2/%3").arg(Wallhaven.totalResults).arg(Wallhaven.currentPage).arg(Wallhaven.lastPage);
                        return Tr.tr("Browse & install wallpapers");
                    }
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            // Sorting filter pills
            RowLayout {
                spacing: Tokens.spacing.extraSmall

                Repeater {
                    model: root.sortingOptions

                    delegate: TextButton {
                        required property var modelData

                        text: modelData.label
                        type: TextButton.Tonal
                        isToggle: true
                        checked: Wallhaven.sorting === modelData.id
                        radius: Tokens.rounding.full
                        horizontalPadding: Tokens.padding.medium
                        verticalPadding: Tokens.padding.extraSmall
                        font: Tokens.font.label.medium
                        onClicked: {
                            if (Wallhaven.sorting !== modelData.id) {
                                Wallhaven.sorting = modelData.id;
                                Wallhaven.search(root.extractQuery(), true);
                            }
                        }
                    }
                }
            }

            // Purity filter pill
            TextButton {
                text: Wallhaven.purity === "110" ? Tr.tr("SFW + Sketchy") : Tr.tr("SFW")
                type: TextButton.Tonal
                isToggle: true
                checked: Wallhaven.purity === "110"
                radius: Tokens.rounding.full
                horizontalPadding: Tokens.padding.medium
                verticalPadding: Tokens.padding.extraSmall
                font: Tokens.font.label.medium
                onClicked: {
                    Wallhaven.purity = Wallhaven.purity === "100" ? "110" : "100";
                    Wallhaven.search(root.extractQuery(), true);
                }
            }
        }

        // Main grid area
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            GridView {
                id: grid

                readonly property int columns: Math.max(2, Math.min(4, Math.floor(width / 220)))

                anchors.fill: parent
                clip: true
                cellWidth: Math.floor(width / columns)
                cellHeight: Math.round(cellWidth * 0.58) + 48
                cacheBuffer: cellHeight
                currentIndex: 0
                visible: count > 0

                model: Wallhaven.resultsModel

                onCountChanged: {
                    if (currentIndex >= count)
                        currentIndex = Math.max(0, count - 1);
                }

                StyledScrollBar.vertical: StyledScrollBar {
                    flickable: grid
                }

                onAtYEndChanged: {
                    if (atYEnd && count > 0)
                        Wallhaven.loadNextPage();
                }

                onContentYChanged: {
                    if (contentHeight > 0 && contentY + height >= contentHeight - cellHeight)
                        Wallhaven.loadNextPage();
                }

                delegate: WallhavenItem {
                    width: grid.cellWidth
                    height: grid.cellHeight
                    screenState: root.screenState
                    onPreviewRequested: (item, itemIndex) => {
                        grid.currentIndex = itemIndex;
                        root.previewItem = item;
                    }
                }

                footer: Item {
                    width: grid.width
                    height: Wallhaven.loadingMore ? 52 : (Wallhaven.currentPage < Wallhaven.lastPage && grid.count > 0 ? 48 : 0)
                    visible: height > 0

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: Tokens.spacing.small
                        visible: Wallhaven.loadingMore

                        LoadingIndicator {
                            implicitSize: 24
                            animated: Wallhaven.loadingMore
                        }

                        StyledText {
                            text: Tr.tr("Loading more…")
                            font: Tokens.font.body.small
                            color: Colours.palette.m3onSurfaceVariant
                        }
                    }

                    TextButton {
                        anchors.centerIn: parent
                        visible: !Wallhaven.loadingMore && Wallhaven.currentPage < Wallhaven.lastPage && grid.count > 0
                        text: Tr.tr("Load more")
                        type: TextButton.Tonal
                        radius: Tokens.rounding.full
                        onClicked: Wallhaven.loadNextPage()
                    }
                }
            }

            // Initial loading state
            ColumnLayout {
                anchors.centerIn: parent
                spacing: Tokens.spacing.medium
                visible: Wallhaven.loading && grid.count === 0

                LoadingIndicator {
                    Layout.alignment: Qt.AlignHCenter
                    implicitSize: 44
                    animated: visible
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Tr.tr("Searching Wallhaven…")
                    font: Tokens.font.body.medium
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            // Error state
            ColumnLayout {
                anchors.centerIn: parent
                spacing: Tokens.spacing.small
                visible: !!Wallhaven.error && !Wallhaven.loading && grid.count === 0

                MaterialIcon {
                    Layout.alignment: Qt.AlignHCenter
                    text: "cloud_off"
                    color: Colours.palette.m3error
                    fontStyle: Tokens.font.icon.extraLarge
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Wallhaven.error
                    font: Tokens.font.body.medium
                    color: Colours.palette.m3onSurfaceVariant
                    horizontalAlignment: Text.AlignHCenter
                }

                IconTextButton {
                    Layout.alignment: Qt.AlignHCenter
                    icon: "refresh"
                    text: Tr.tr("Retry")
                    type: TextButton.Tonal
                    radius: Tokens.rounding.full
                    onClicked: Wallhaven.search(root.extractQuery(), true)
                }
            }

            // Empty state
            ColumnLayout {
                anchors.centerIn: parent
                spacing: Tokens.spacing.small
                visible: !Wallhaven.loading && !Wallhaven.error && grid.count === 0

                MaterialIcon {
                    Layout.alignment: Qt.AlignHCenter
                    text: "image_search"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.extraLarge
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Tr.tr("No wallpapers found")
                    font: Tokens.font.body.builders.large.weight(Font.Medium).build()
                    color: Colours.palette.m3onSurfaceVariant
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Tr.tr("Try searching for something else")
                    font: Tokens.font.body.medium
                    color: Colours.palette.m3onSurfaceVariant
                }
            }
        }
    }

    // Larger Preview Overlay
    StyledRect {
        id: previewOverlay

        readonly property bool isDownloading: Wallhaven.isDownloading(root.previewItem?.id ?? "")
        readonly property bool isDownloaded: Wallhaven.isDownloaded(root.previewItem)

        anchors.fill: parent
        radius: Tokens.rounding.large
        color: Colours.layer(Colours.palette.m3surface, 1)
        opacity: root.hasPreview ? 1 : 0
        scale: root.hasPreview ? 1 : 0.96
        visible: opacity > 0

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on scale {
            Anim {}
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            spacing: Tokens.spacing.medium

            // Preview top bar
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                IconButton {
                    icon: "arrow_back"
                    type: IconButton.Tonal
                    radius: Tokens.rounding.full
                    onClicked: root.closePreview()
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.previewItem ? `#${root.previewItem.id} • ${root.previewItem.resolution}` : ""
                    font: Tokens.font.title.small
                    color: Colours.palette.m3onSurface
                    elide: Text.ElideRight
                }

                IconButton {
                    icon: "close"
                    type: IconButton.Text
                    radius: Tokens.rounding.full
                    onClicked: root.closePreview()
                }
            }

            // Preview image
            StyledClippingRect {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Tokens.rounding.large
                color: Colours.tPalette.m3surfaceContainer

                Image {
                    id: fullPreviewImage

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.small
                    asynchronous: true
                    cache: true
                    fillMode: Image.PreserveAspectFit
                    source: root.previewItem?.path ?? ""
                    opacity: status === Image.Ready ? 1 : 0

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small
                    visible: fullPreviewImage.status === Image.Loading

                    LoadingIndicator {
                        Layout.alignment: Qt.AlignHCenter
                        implicitSize: 40
                        animated: visible
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: Tr.tr("Loading preview…")
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }

                MaterialIcon {
                    anchors.centerIn: parent
                    visible: fullPreviewImage.status === Image.Error
                    text: "broken_image"
                    color: Colours.palette.m3error
                    fontStyle: Tokens.font.icon.extraLarge
                }
            }

            // Preview metadata & actions
            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                // Metadata chips
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall

                    Repeater {
                        model: root.previewItem ? [
                            root.previewItem.resolution,
                            root.previewItem.category,
                            root.previewItem.purity.toUpperCase(),
                            root.previewItem.fileType,
                            root.previewItem.fileSizeText
                        ].filter(v => !!v) : []

                        delegate: StyledRect {
                            required property string modelData

                            radius: Tokens.rounding.small
                            color: Colours.palette.m3secondaryContainer
                            implicitWidth: chipText.implicitWidth + Tokens.padding.small * 2
                            implicitHeight: chipText.implicitHeight + Tokens.padding.extraSmall * 2

                            StyledText {
                                id: chipText

                                anchors.centerIn: parent
                                text: modelData
                                font: Tokens.font.label.small
                                color: Colours.palette.m3onSecondaryContainer
                            }
                        }
                    }
                }

                IconTextButton {
                    icon: previewOverlay.isDownloaded ? "check_circle" : "download"
                    text: previewOverlay.isDownloading ? Tr.tr("Downloading…") : (previewOverlay.isDownloaded ? Tr.tr("Downloaded") : Tr.tr("Download"))
                    type: IconTextButton.Tonal
                    radius: Tokens.rounding.full
                    disabled: !root.previewItem || previewOverlay.isDownloading || previewOverlay.isDownloaded
                    onClicked: Wallhaven.download(root.previewItem, false)
                }

                IconTextButton {
                    icon: "wallpaper"
                    text: previewOverlay.isDownloaded ? Tr.tr("Apply Wallpaper") : Tr.tr("Download & Apply")
                    type: IconTextButton.Filled
                    radius: Tokens.rounding.full
                    disabled: !root.previewItem || previewOverlay.isDownloading
                    onClicked: {
                        if (previewOverlay.isDownloaded) {
                            Wallpapers.setWallpaper(Wallhaven.localPathFor(root.previewItem));
                            root.screenState.launcher = false;
                        } else {
                            Wallhaven.download(root.previewItem, true);
                        }
                    }
                }
            }
        }
    }
}
