pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Hyprland
import Caelestia.Config
import qs.services

// A thumbnail that follows its window's geometry with the window animation
WindowThumb {
    id: root

    required property HyprlandToplevel modelData
    property rect geom
    property bool animate: false
    property bool _landing: false // gliding home after a drag release
    property bool _snapping: false

    readonly property var ipc: modelData?.lastIpcObject ?? null
    readonly property string wsAddr: modelData?.workspace?.address ?? ""
    readonly property bool ignored: Hypr.isToplevelIgnored(modelData, GlobalConfig.bar.workspaces.ignoredTags)
    readonly property bool isDragged: MissionDrag.dragActive && MissionDrag.draggedAddress === String(modelData?.address ?? "").replace(/^0x/, "")
    readonly property list<real> morphCurve: [0.093, 0.024, 0.157, 0.415, 0.298, 0.7, 0.375, 0.857, 0.447, 1.096, 1, 1]

    // Keeps the last good value while IPC is empty
    property rect box
    property bool settled

    function place(): void {
        if (geom.width <= 0 || geom.height <= 0)
            return;
        box = geom;
        if (!settled)
            Qt.callLater(() => root.settled = true);
    }

    // Strictly for drag release: snap without anim to fromRect, then glide to geom
    function settleFrom(fromRect: rect): void {
        if (geom.width <= 0 || geom.height <= 0)
            return;
        _landing = false;
        _snapping = true;
        box = fromRect;
        _snapping = false;
        _landing = true;
        box = geom;
        endAnim.restart();
    }

    toplevel: modelData
    width: box.width
    height: box.height

    onGeomChanged: place()
    Component.onCompleted: place()

    Timer {
        id: endAnim

        interval: 220
        onTriggered: root._landing = false
    }

    // Two motions: the window morph when the layout changes, a shorter glide on landing
    Behavior on box {
        enabled: !root._snapping && (root._landing || (root.settled && root.animate))

        PropertyAnimation {
            duration: root._landing ? 200 : 320
            easing.type: root._landing ? Easing.OutCubic : Easing.BezierSpline
            easing.bezierCurve: root.morphCurve
        }
    }
}
