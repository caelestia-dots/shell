pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import Caelestia.Config
import Caelestia.Scheme
import qs.services
import qs.utils

// The one window preview: stage, strip, drag clone and reorder card differ only in size
ClippingRectangle {
    id: root

    required property ShellScreen screen
    property HyprlandToplevel toplevel: null
    property string pool // Which LiveCaptures to draw from: one per surface
    property Item backdrop: null
    property bool frozen // holds the last frame, e.g. while the window is being dragged
    property rect backdropRect: Qt.rect(root.x, root.y, root.width, root.height)

    readonly property Item source: MissionControlState.captureFor(screen, toplevel, pool)
    readonly property bool hasContent: source?.hasContent ?? false // qmllint disable missing-property
    readonly property url grabUrl: source?.grabUrl ?? "" // qmllint disable missing-property

    // A picture that exists when the thumbnail is made shows at once; only later arrivals fade
    property bool armed

    // Set once a frame has arrived, which is then held while LiveCaptures takes a new capture
    property bool seen

    onHasContentChanged: {
        console.log("[MCthumb]", toplevel?.address ?? "", `source=${source !== null}`, `hasContent=${hasContent}`, `grabUrl=${grabUrl}`);
        if (hasContent)
            seen = true;
    }
    onToplevelChanged: seen = hasContent

    // Temporary diagnostics: is the LiveCaptures item found, and does it have a grab?
    onSourceChanged: console.log("[MCthumb]", toplevel?.address ?? "", `source=${source !== null}`, `hasContent=${hasContent}`, `grabUrl=${grabUrl}`)

    Component.onCompleted: {
        console.log("[MCthumb] created", toplevel?.address ?? "", `source=${source !== null}`, `hasContent=${hasContent}`, `grabUrl=${grabUrl}`);
        seen = seen || hasContent;
        Qt.callLater(() => root.armed = true);
    }

    radius: Tokens.rounding.small
    color: Colours.palette.surfaceContainerHigh

    ShaderEffectSource {
        id: backdropSource

        anchors.fill: parent
        visible: root.backdrop !== null
        live: false
        sourceItem: root.backdrop
        sourceRect: root.backdropRect

        onSourceItemChanged: {
            if (sourceItem)
                scheduleUpdate();
        }
        onSourceRectChanged: {
            if (sourceItem && root.visible)
                scheduleUpdate();
        }
    }

    // Shell tint behind translucent windows, in with the texture
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colours.palette.surfaceContainerHigh, root.backdrop ? 0.6 : 1)
        opacity: texture.opacity
    }

    // Darker tint and icon, out as the texture comes in
    Item {
        id: placeholder

        anchors.fill: parent
        opacity: 1 - texture.opacity

        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Qt.darker(Colours.palette.surfaceContainerHigh, 4), root.backdrop ? 0.6 : 1)
        }

        IconImage {
            anchors.centerIn: parent
            implicitSize: Math.max(1, Math.min(root.width, root.height) / 2)
            source: Icons.getAppIcon(root.toplevel?.lastIpcObject.class ?? "", "image-missing")
        }
    }

    // Downsampled snapshot image (native DMA-BUF was already released by LiveCaptures)
    Image {
        id: texture

        anchors.fill: parent
        source: root.grabUrl
        fillMode: Image.Stretch
        smooth: true
        cache: false
        asynchronous: false
        opacity: 0

        states: State {
            name: "live"
            when: root.hasContent || root.seen

            PropertyChanges {
                texture.opacity: 1
            }
        }

        // Only on the way in
        transitions: Transition {
            to: "live"
            enabled: root.armed

            NumberAnimation {
                target: texture
                property: "opacity"
                duration: Tokens.anim.durations.small
                easing.type: Easing.InOutQuad
            }
        }
    }
}
