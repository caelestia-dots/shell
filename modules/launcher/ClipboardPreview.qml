pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.modules.launcher.services

// Ported from Caelestia PR #1298's ClipboardPreview.qml: the selected image
// entry shown at full size in its own panel beside the launcher, decoded
// from cliphist on the fly.
Item {
    id: root

    property var currentItem: null
    property bool shouldShow: false

    property bool imageLoadError: false

    readonly property bool hasImage: source.hasImage && !imageLoadError
    readonly property string imageSource: source.source

    readonly property string imageHelper: `${Quickshell.shellDir}/assets/menu/bin/menu-clipboard-image`

    readonly property real rounding: Config.border.rounding

    property real lastValidHeight: 0

    readonly property real targetHeight: {
        if (!shouldShow || !hasImage) {
            return 0;
        }

        if (source.needsApproval)
            return 130;

        // implicitWidth/Height are the loaded image's intrinsic size;
        // sourceSize is never set here, so it would read 0 forever.
        if (previewImage.status === Image.Ready && previewImage.implicitHeight > 0) {
            const aspectRatio = previewImage.implicitWidth / previewImage.implicitHeight;
            const maxHeight = 600;
            const minHeight = 200;
            const availableWidth = width - (Tokens.padding.medium * 2);
            const calculatedHeight = (availableWidth / aspectRatio) + (Tokens.padding.medium * 2);
            const newHeight = Math.max(minHeight, Math.min(maxHeight, calculatedHeight));
            lastValidHeight = newHeight;
            return newHeight;
        }

        return lastValidHeight;
    }

    height: targetHeight

    enabled: shouldShow && hasImage

    visible: height > (rounding * 2)

    clip: false

    onCurrentItemChanged: {
        imageLoadError = false;
        if (!source.hasImage)
            lastValidHeight = 0;
    }

    ClipboardPreviewSource {
        id: source

        entry: root.currentItem?.modelData ?? null
    }

    Process {
        id: createGrab

        property var selected

        command: [root.imageHelper, "create"]
        stdout: StdioCollector {
            onStreamFinished: {
                const path = text.trim();
                const item = createGrab.selected;
                if (!path)
                    return;
                if (root.currentItem?.modelData !== item || !previewImage.grabToImage(result => {
                    if (root.currentItem?.modelData === item && result.saveToFile(path))
                        copyGrabbedImageProcess.exec([root.imageHelper, "copy", path]);
                    else
                        Quickshell.execDetached(["rm", "-f", "--", path]);
                }))
                    Quickshell.execDetached(["rm", "-f", "--", path]);
            }
        }
    }

    Process {
        id: copyGrabbedImageProcess

        onExited: (exitCode, exitStatus) => { // qmllint disable signal-handler-parameters
            if (exitCode === 0) {
                if (GlobalConfig.utilities.toasts.launcherCopy)
                    Toaster.toast(Tr.tr("Image copied"), Tr.tr("Copied image to clipboard"), "image");
                Clipboard.refresh();
            } else {
                Toaster.toast(Tr.tr("Copy failed"), Tr.tr("Failed to copy image"), "error");
            }
        }
    }

    Behavior on height {
        enabled: root.targetHeight === 0 || root.height === 0 || Math.abs(root.targetHeight - root.height) > 5

        Anim {
            type: Anim.DefaultSpatial
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.medium
        spacing: 0

        Item {
            id: imageContainer

            property string displayedSource: ""
            property string pendingSource: ""

            Layout.fillWidth: true
            Layout.fillHeight: true

            onPendingSourceChanged: {
                if (pendingSource !== "") {
                    fadeOutIn.restart();
                } else if (root.imageSource === "") {
                    fadeOutIn.stop();
                    displayedSource = "";
                    previewImage.source = "";
                }
            }

            Image {
                id: previewImage

                anchors.fill: parent
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: false
                visible: opacity > 0
                opacity: (root.shouldShow && root.hasImage && status === Image.Ready) ? 1 : 0

                onStatusChanged: {
                    if (status === Image.Error && imageContainer.displayedSource === root.imageSource)
                        root.imageLoadError = true;
                }

                Behavior on opacity {
                    NumberAnimation {
                        duration: Tokens.anim.durations.small
                        easing.type: Easing.InOutQuad
                    }
                }
            }

            Connections {
                function onImageSourceChanged() {
                    imageContainer.pendingSource = root.imageSource;
                }

                target: root
            }

            SequentialAnimation {
                id: fadeOutIn

                NumberAnimation {
                    target: previewImage
                    property: "opacity"
                    to: 0
                    duration: Tokens.anim.durations.small
                    easing.type: Easing.InOutQuad
                }

                ScriptAction {
                    script: {
                        imageContainer.displayedSource = imageContainer.pendingSource;
                        previewImage.source = imageContainer.displayedSource;
                        imageContainer.pendingSource = "";
                    }
                }

                NumberAnimation {
                    target: previewImage
                    property: "opacity"
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing.type: Easing.InOutQuad
                }
            }

            Column {
                anchors.centerIn: parent
                visible: source.needsApproval
                spacing: Tokens.spacing.small

                StyledText {
                    width: imageContainer.width - Tokens.padding.large
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: source.needsApproval ? Tr.tr("Load image from %1?").arg(source.remoteUrl.split("/")[2]) : ""
                }

                IconButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    icon: "cloud_download"
                    Accessible.name: Tr.tr("Load remote image")
                    onClicked: source.approvedFor = source.entry
                }
            }

            StyledText {
                anchors.centerIn: parent
                text: source.loading ? Tr.tr("Loading...") : ""
                horizontalAlignment: Text.AlignHCenter
                color: Colours.palette.onSurfaceVariant
                font: Tokens.font.body.medium
                opacity: text !== "" ? 1 : 0
                visible: opacity > 0

                Behavior on opacity {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }
        }
    }

    IconButton {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: Tokens.padding.medium + Tokens.padding.small
        anchors.rightMargin: Tokens.padding.medium + Tokens.padding.small
        z: 10
        icon: "content_copy"
        type: IconButton.Filled
        visible: {
            if (!root.currentItem?.modelData)
                return false;
            const data = root.currentItem.modelData;
            return data.hasImageUrl === true && root.imageSource !== "" && imageContainer.displayedSource === root.imageSource && previewImage.status === Image.Ready;
        }
        onClicked: {
            if (createGrab.running || copyGrabbedImageProcess.running)
                return;
            createGrab.selected = root.currentItem?.modelData;
            createGrab.running = true;
        }
    }
}
