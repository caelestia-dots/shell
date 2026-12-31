pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components.controls
import qs.modules.launcher.items
import qs.modules.launcher.services

PathView {
    id: root

    required property SearchBar search
    required property string role
    required property var screenState
    required property var panels
    required property var content

    readonly property int itemWidth: 340 + Tokens.padding.medium * 2
    readonly property string searchText: root.search.text.split(" ").slice(1).join(" ").trim()
    readonly property string currentFamily: Fonts.currentForRole(root.role)
    readonly property string currentStyle: Fonts.currentStyleForRole(root.role)
    readonly property string actionPrefix: `${GlobalConfig.launcher.actionPrefix}${root.role === "mono" ? "monofont" : "font"} `
    readonly property bool inFontMode: root.search.text.startsWith(root.actionPrefix)

    property bool previewEngaged: false
    property bool _syncingIndex: false

    function _inFontMode(): bool {
        return root.inFontMode;
    }

    function _stopPreview(): void {
        previewTimer.stop();
        root.previewEngaged = false;
        Fonts.stopPreview();
    }

    function _schedulePreview(): void {
        if (!root.previewEngaged) {
            previewTimer.stop();
            return;
        }
        if (!root.screenState.launcher || !root._inFontMode()) {
            root._stopPreview();
            return;
        }
        previewTimer.restart();
    }

    function syncCurrentIndex(): void {
        if (root.searchText || Fonts.previewActive)
            return;

        let idx = scriptModel.values.findIndex(f => f.id === root.currentStyle);
        if (idx < 0)
            idx = scriptModel.values.findIndex(f => f.family === root.currentFamily);
        if (idx < 0)
            idx = scriptModel.values.findIndex(f => f.id === "caelestia");
        if (idx >= 0 && root.currentIndex !== idx) {
            root._syncingIndex = true;
            root.currentIndex = idx;
            root._syncingIndex = false;
        }
    }

    readonly property int numItems: {
        const screen = (QsWindow.window as QsWindow)?.screen;
        if (!screen)
            return 0;

        const barMargins = Math.max(Config.border.thickness, panels.bar.implicitWidth);
        let outerMargins = 0;
        if (panels.popouts.hasCurrent && panels.popouts.currentCenter + panels.popouts.nonAnimHeight / 2 > screen.height - content.implicitHeight - Config.border.thickness * 2)
            outerMargins = panels.popouts.nonAnimWidth;
        if (panels.utilities.shouldBeActive && panels.utilities.implicitWidth > outerMargins)
            outerMargins = panels.utilities.implicitWidth;
        const maxWidth = screen.width - Config.border.rounding * 4 - (barMargins + outerMargins) * 2;

        if (maxWidth <= 0)
            return 0;

        const maxItemsOnScreen = Math.floor(maxWidth / itemWidth);
        const visible = Math.min(maxItemsOnScreen, 5, scriptModel.values.length);

        if (visible === 2)
            return 1;
        if (visible > 1 && visible % 2 === 0)
            return visible - 1;
        return visible;
    }

    model: ScriptModel {
        id: scriptModel

        values: Fonts.query(root.role, root.searchText)
        onValuesChanged: {
            if (root.searchText) {
                root._syncingIndex = true;
                root.currentIndex = 0;
                root._syncingIndex = false;
                return;
            }
            root.syncCurrentIndex();
        }
    }

    Timer {
        id: previewTimer

        interval: 90

        onTriggered: {
            if (!root._inFontMode() || !root.screenState.launcher) {
                root._stopPreview();
                return;
            }
            if (!root.previewEngaged)
                return;
            if (!root.currentItem) {
                if (Fonts.previewActive)
                    Fonts.stopPreview();
                return;
            }

            const entry = (root.currentItem as FontItem).modelData;
            if (!entry)
                return;

            if (entry.id === root.currentStyle) {
                if (Fonts.previewActive)
                    Fonts.stopPreview();
                return;
            }
            Fonts.preview(root.role, entry);
        }
    }

    Component.onCompleted: {
        if (root._inFontMode())
            root.syncCurrentIndex();
        else
            root._stopPreview();
    }
    Component.onDestruction: root._stopPreview()

    onRoleChanged: {
        root._stopPreview();
        root.syncCurrentIndex();
    }

    onCurrentFamilyChanged: root.syncCurrentIndex()

    onCurrentStyleChanged: root.syncCurrentIndex()

    onCurrentIndexChanged: {
        if (root._syncingIndex)
            return;
        if (!root._inFontMode() || !root.screenState.launcher)
            return;
        root.previewEngaged = true;
        root._schedulePreview();
    }

    onCurrentItemChanged: {
        if (root.previewEngaged)
            root._schedulePreview();
    }

    onInFontModeChanged: {
        if (!root.inFontMode)
            root._stopPreview();
    }

    onSearchTextChanged: {
        if (!root._inFontMode()) {
            root._stopPreview();
            return;
        }
        if (root.searchText.length > 0) {
            root.previewEngaged = true;
            root._schedulePreview();
        } else {
            root._stopPreview();
            root.syncCurrentIndex();
        }
    }

    Connections {
        function onLauncherChanged(): void {
            if (!root.screenState.launcher)
                root._stopPreview();
        }

        target: root.screenState
    }

    implicitWidth: Math.min(numItems, count) * itemWidth
    pathItemCount: numItems
    cacheItemCount: 4

    snapMode: PathView.SnapToItem
    preferredHighlightBegin: 0.5
    preferredHighlightEnd: 0.5
    highlightRangeMode: PathView.StrictlyEnforceRange

    delegate: FontItem {
        role: root.role
        screenState: root.screenState
    }

    path: Path {
        startY: root.height / 2

        PathAttribute {
            name: "z"
            value: 0
        }
        PathLine {
            x: root.width / 2
            relativeY: 0
        }
        PathAttribute {
            name: "z"
            value: 1
        }
        PathLine {
            x: root.width
            relativeY: 0
        }
    }

    CustomMouseArea {
        function onWheel(event: WheelEvent): void {
            if (event.angleDelta.y > 0)
                root.decrementCurrentIndex();
            else if (event.angleDelta.y < 0)
                root.incrementCurrentIndex();
        }

        anchors.fill: parent
    }
}
