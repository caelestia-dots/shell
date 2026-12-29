pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.services

// Card-sized clipping container around the real-size AnimatedThumb so dragged
// windows clip cleanly to the workspace card bounds without ever squishing.
Item {
    id: root

    required property HyprlandToplevel modelData
    required property ShellScreen screen
    required property var hostCard // The WorkspaceCard this window is drawn on, or null
    readonly property alias wsAddr: thumb.wsAddr

    signal activated

    x: hostCard ? hostCard.x : 0
    y: hostCard ? hostCard.y : 0
    width: hostCard ? hostCard.areaWidth : 0
    height: hostCard ? hostCard.areaHeight : 0
    clip: true
    visible: hostCard !== null
    z: thumb.z

    AnimatedThumb {
        id: thumb

        readonly property bool grabbed: WindowDrag.active && !MissionDrag.cloneMorphed && String(modelData.address).replace(/^0x/, "") === WindowDrag.address
        readonly property real dragX: root.hostCard ? ((WindowDrag.x - root.screen.x) / Math.max(1, root.screen.width)) * root.hostCard.areaWidth - origin.width / 2 : 0
        readonly property real dragY: root.hostCard ? ((WindowDrag.y - root.screen.y) / Math.max(1, root.screen.height)) * root.hostCard.areaHeight - origin.height / 2 : 0
        property bool holding
        property rect origin

        function settle(): void {
            if (!holding || WindowDrag.active)
                return;
            const from = Qt.rect(x, y, width, height);
            holding = false;
            settleFrom(from);
        }

        modelData: root.modelData
        screen: root.screen
        geom: {
            if (!root.hostCard || !ipc?.at || !ipc?.size || !root.screen || root.screen.width <= 0 || root.screen.height <= 0)
                return Qt.rect(0, 0, 0, 0);
            const ws = String(root.modelData?.workspace?.address ?? "");
            const ignoredTags = GlobalConfig.bar.workspaces.ignoredTags;
            const list = Hypr.toplevels.values;
            let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
            for (let i = 0; i < list.length; i++) {
                const t = list[i];
                if (!t || String(t.workspace?.address ?? "") !== ws || Hypr.isToplevelIgnored(t, ignoredTags))
                    continue;
                const ti = t.lastIpcObject;
                if (!ti?.at || !ti?.size || ti.size[0] <= 0 || ti.size[1] <= 0)
                    continue;
                minX = Math.min(minX, ti.at[0]);
                minY = Math.min(minY, ti.at[1]);
                maxX = Math.max(maxX, ti.at[0] + ti.size[0]);
                maxY = Math.max(maxY, ti.at[1] + ti.size[1]);
            }
            if (!Number.isFinite(minX) || maxX <= minX || maxY <= minY)
                return Qt.rect(0, 0, 0, 0);
            const pad = 4;
            const availW = Math.max(1, root.hostCard.areaWidth - pad * 2);
            const availH = Math.max(1, root.hostCard.areaHeight - pad * 2);
            const bboxW = maxX - minX;
            const bboxH = maxY - minY;
            const scale = Math.min(availW / bboxW, availH / bboxH);
            const offsetX = (root.hostCard.areaWidth - bboxW * scale) / 2;
            const offsetY = (root.hostCard.areaHeight - bboxH * scale) / 2;
            const rx = offsetX + (ipc.at[0] - minX) * scale;
            const ry = offsetY + (ipc.at[1] - minY) * scale;
            const rw = ipc.size[0] * scale;
            const rh = ipc.size[1] * scale;
            return Qt.rect(rx, ry, Math.max(0, rw), Math.max(0, rh));
        }
        frozen: holding
        backdrop: root.hostCard ? root.hostCard.blurredBackdrop : null
        backdropRect: Qt.rect(x, y, width, height)
        visible: !ignored && root.hostCard !== null && (holding ? origin.width : box.width) > 0
        x: holding ? dragX : box.x
        y: holding ? dragY : box.y
        width: holding ? origin.width : box.width
        height: holding ? origin.height : box.height
        z: (ipc?.floating ? 10 : 1) + (holding ? 12 : 0)
        opacity: {
            if (!root.hostCard)
                return 0;
            const base = isDragged ? 0.3 : (MissionControlState.shiftHeld && root.hostCard.isOccupied ? 0.55 : 1);
            return base * root.hostCard.opacity;
        }

        onGrabbedChanged: {
            if (grabbed && root.hostCard) {
                origin = (geom.width > 0 && geom.height > 0) ? geom : Qt.rect(box.x, box.y, box.width, box.height);
                holding = true;
            } else if (MissionDrag.cloneMorphed) {
                holding = false;
            }
        }

        onGeomChanged: settle()

        Behavior on opacity {
            Anim {
                duration: Math.max(100, Math.min(120, Tokens.anim.durations.small))
            }
        }

        Connections {
            function onFinished(): void {
                thumb.settle();
            }

            target: WindowDrag
        }

        MouseArea {
            property point start
            property point grab
            property bool dragging: false

            anchors.fill: parent
            enabled: thumb.visible && (dragging || !(MissionControlState.shiftHeld && root.hostCard?.isOccupied))
            preventStealing: true
            cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

            onPressed: e => {
                start = mapToItem(null, e.x, e.y);
                grab = Qt.point(e.x / width, e.y / height);
                dragging = false;
            }

            onPositionChanged: e => {
                if (!pressed)
                    return;
                const p = mapToItem(null, e.x, e.y);
                if (!dragging && Math.hypot(p.x - start.x, p.y - start.y) > drag.threshold) {
                    dragging = true;
                    MissionDrag.beginInternalDrag(
                        thumb.modelData,
                        thumb.wsAddr,
                        "strip",
                        root.screen,
                        p,
                        Qt.size(thumb.width, thumb.height),
                        grab
                    );
                }
                if (dragging)
                    MissionDrag.updateInternalDrag(root.screen, p);
            }

            onReleased: e => {
                if (dragging || (MissionDrag.dragActive && MissionDrag.dragSource !== "external")) {
                    // Drop is committed by Hyprland's mc-lmb-up bind (survives releaseAllMouseButtons)
                    dragging = false;
                    return;
                }
                root.activated();
            }

            onCanceled: {
                dragging = false;
            }
        }
    }
}
