pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components
import qs.components.filedialog
import qs.utils

Item {
    id: root

    required property ScreenState screenState
    readonly property FileDialog facePicker: FileDialog {
        title: Tr.tr("Select a profile picture")
        filters: FileSystemModel.Images | FileSystemModel.Videos
        onAccepted: path => {
            if (CUtils.copyFile(Qt.resolvedUrl(path), Qt.resolvedUrl(`${Paths.home}/.face`)))
                // TRANSLATORS: %1 = a file path
                Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "low", "-h", `STRING:image-path:${path}`, Tr.tr("Profile picture changed"), Tr.tr("Profile picture changed to %1").arg(Paths.shortenHome(path))]);
            else
                // TRANSLATORS: %1 = a file path
                Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "critical", Tr.tr("Unable to change profile picture"), Tr.tr("Failed to change profile picture to %1").arg(Paths.shortenHome(path))]);
        }
    }

    readonly property bool twoStageActive: Config.dashboard.twoStage && Config.dashboard.enabled && Config.dashboard.showOnHover
    readonly property bool shouldBeActive: screenState.dashboard && Config.dashboard.enabled && (!twoStageActive || Config.dashboard.showDashboard || Config.dashboard.showMedia || Config.dashboard.showPerformance || Config.dashboard.showWeather)
    readonly property bool expanded: !screenState.dashboardCompact || !twoStageActive
    readonly property real liveFullWidth: (content.item as Content)?.implicitWidth ?? 0
    readonly property real liveFullHeight: (content.item as Content)?.implicitHeight ?? 0
    // Keep the last real dimensions while the content loader unloads during close,
    // so the blob backing stays alive for the edge dip-bounce.
    property real lastFullWidth: 854 // Hard coded fallback for first open
    property real lastFullHeight: 0
    readonly property real fullWidth: liveFullWidth > 0 ? liveFullWidth : lastFullWidth
    readonly property real fullHeight: liveFullHeight > 0 ? liveFullHeight : lastFullHeight
    readonly property real previewWidth: (preview.item as Preview)?.implicitWidth ?? 0
    readonly property real previewHeight: (preview.item as Preview)?.implicitHeight ?? 0
    readonly property real liveNonAnimHeight: (content.item as Content)?.nonAnimHeight ?? 0
    readonly property real nonAnimHeight: liveNonAnimHeight > 0 ? liveNonAnimHeight : fullHeight
    property real offsetScale: shouldBeActive ? 0 : 1
    property real expandProgress: expanded ? 1 : 0

    // The preview is created on first hover rather than at shell startup so
    // its text is rasterised after fonts/tokens have settled.
    property bool previewLoaded: false

    // The hidden notch can't be relied on for its width, so remember the last one shown
    function rememberWidth(): void {
        if (twoStageActive && root.visible && preview.visible && previewWidth > 0)
            screenState.dashboardCompactWidth = Math.ceil(previewWidth);
    }

    function tabIndexFor(section: string): int {
        const sections = ["dashboard", "media", "performance", "weather"];
        const enabled = [Config.dashboard.showDashboard, Config.dashboard.showMedia, Config.dashboard.showPerformance, Config.dashboard.showWeather];
        let index = 0;
        for (let i = 0; i < sections.length; i++) {
            if (!enabled[i])
                continue;
            if (sections[i] === section)
                return index;
            index++;
        }
        return 0;
    }

    function previewTabAt(wrapperX: real): int {
        const item = preview.item as Preview;
        if (!item)
            return 0;
        const localX = root.mapToItem(item, wrapperX, 0).x;
        return tabIndexFor(item.sectionAt(localX));
    }

    visible: offsetScale < 1
    clip: true
    anchors.topMargin: (-implicitHeight - 5) * offsetScale
    implicitWidth: previewWidth + (fullWidth - previewWidth) * expandProgress
    opacity: 1 - offsetScale

    onLiveFullWidthChanged: if (liveFullWidth > 0)
        lastFullWidth = liveFullWidth
    onLiveFullHeightChanged: if (liveFullHeight > 0)
        lastFullHeight = liveFullHeight
    onShouldBeActiveChanged: {
        if (shouldBeActive)
            previewLoaded = true;
    }
    onPreviewWidthChanged: rememberWidth()
    onVisibleChanged: rememberWidth()
    // Fully closed, so the next open is expanded unless a hover says otherwise
    onOffsetScaleChanged: {
        if (offsetScale === 1)
            screenState.dashboardCompact = false;
    }

    // Follows the content while open and keeps the last value while closing
    Binding on implicitHeight {
        when: root.shouldBeActive
        value: root.previewHeight + (root.fullHeight - root.previewHeight) * root.expandProgress
        restoreMode: Binding.RestoreNone
    }

    Behavior on offsetScale {
        id: offsetBehavior

        NumberAnimation {
            duration: Tokens.anim.durations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: offsetBehavior.targetValue === 1 && !root.expanded ? [0.38, 1.65, 0.22, 1, 1, 1]    // compact, closing
            : [0.38, 1.21, 0.22, 1, 1, 1]    // everything else
        }
    }

    Behavior on expandProgress {
        enabled: root.offsetScale < 1

        Anim {}
    }

    Loader {
        id: preview

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter

        active: root.previewLoaded || root.shouldBeActive
        opacity: Math.max(0, 1 - root.expandProgress / 0.4)
        visible: opacity > 0
        enabled: root.expandProgress < 0.4

        sourceComponent: Preview {
            active: root.visible && root.expandProgress < 0.4
        }
    }

    Loader {
        id: content

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        active: root.shouldBeActive || root.visible
        opacity: Math.max(0, Math.min(1, (root.expandProgress - 0.4) / 0.6))
        visible: opacity > 0

        sourceComponent: Content {
            screenState: root.screenState
            facePicker: root.facePicker
            animateSize: root.visible && root.expanded && root.expandProgress === 1 && root.offsetScale === 0
        }
    }
}
