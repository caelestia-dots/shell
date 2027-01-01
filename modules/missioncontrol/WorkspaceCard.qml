pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

Column {
    id: root

    required property string modelData
    required property ShellScreen screen
    required property var strip // The Content that owns this card
    property bool exiting

    readonly property bool isOccupied: WorkspaceGroups.isWorkspaceOccupied(modelData)
    readonly property bool isActive: modelData === root.strip.activeWs
    readonly property bool isReorderSource: WorkspaceReorder.dragWsFrom === modelData
    readonly property bool isReorderTarget: WorkspaceReorder.dragWsTarget === modelData && !isReorderSource
    readonly property bool isDropHovered: MissionDrag.dragActive && MissionDrag.hoverWs === modelData
    readonly property real areaWidth: area.width
    readonly property real areaHeight: area.height
    readonly property Item blurredBackdrop: null

    spacing: Tokens.spacing.extraSmall
    scale: exiting ? 0.85 : 1
    opacity: exiting ? 0 : (isReorderSource ? 0.35 : 1)

    Component.onCompleted: root.strip.registerCard(root)
    Component.onDestruction: root.strip.unregisterCard(root)

    Behavior on opacity {
        Anim {
            duration: Math.max(100, Math.min(120, Tokens.anim.durations.small))
        }
    }

    Behavior on scale {
        Anim {
            duration: Math.max(100, Math.min(120, Tokens.anim.durations.small))
        }
    }

    ClipRect {
        id: area

        height: Math.max(1, root.height - footer.implicitHeight - root.spacing)
        width: height * root.screen.width / Math.max(1, root.screen.height)
        radius: Tokens.rounding.medium
        color: Colours.palette.surfaceContainer // opaque base

        ShaderEffectSource {
            id: cardWallpaper

            anchors.fill: parent
            sourceItem: root.strip.sharedWallpaper
            visible: root.strip.sharedWallpaper.status === Image.Ready
            live: false

            onSourceItemChanged: {
                if (sourceItem)
                    scheduleUpdate();
            }
            onVisibleChanged: {
                if (visible)
                    scheduleUpdate();
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: !root.exiting
            onClicked: root.strip.switchTo(root.modelData, root.strip.monitor)
        }

        // Shift + Drag workspace reorder handler (occupied cards only)
        MouseArea {
            id: reorderMouse

            property point startWin
            property bool dragging: false

            anchors.fill: parent
            z: 4
            enabled: (MissionControlState.shiftHeld || dragging) && root.isOccupied && !WorkspaceReorder.reorderPaused
            preventStealing: true
            cursorShape: dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor

            onPressed: e => {
                startWin = mapToItem(null, e.x, e.y);
                dragging = false;
            }

            onPositionChanged: e => {
                if (!pressed)
                    return;
                const pWin = mapToItem(null, e.x, e.y);
                const pRoot = mapToItem(root.strip, e.x, e.y);
                if (!dragging && Math.hypot(pWin.x - startWin.x, pWin.y - startWin.y) > drag.threshold) {
                    dragging = true;
                    WorkspaceReorder.beginWsReorder(root.modelData, root.screen, pWin, Qt.size(area.width, area.height));
                }
                if (dragging) {
                    const hitCard = root.strip.cardItemAt(pRoot.x, pRoot.y);
                    const target = hitCard ? String(hitCard.modelData) : "";
                    WorkspaceReorder.updateWsReorder(root.screen, pWin, target);
                }
            }

            onReleased: e => {
                const wasDragging = dragging;
                const pRoot = mapToItem(root.strip, e.x, e.y);
                const hitCard = wasDragging ? root.strip.cardItemAt(pRoot.x, pRoot.y) : null;
                dragging = false;
                WorkspaceReorder.clearWsReorder();
                if (wasDragging && hitCard && hitCard.modelData !== root.modelData)
                    WorkspaceReorder.reorderWorkspaces(Number(root.modelData), Number(hitCard.modelData));
            }

            onCanceled: {
                dragging = false;
                WorkspaceReorder.clearWsReorder();
            }
        }
    }

    Row {
        id: footer

        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Tokens.spacing.extraSmall

        StyledText {
            id: label

            anchors.verticalCenter: parent.verticalCenter
            // Cards carry no numbering under vanilla numbering — raw IDs with
            // gaps are noise on the strip — but the label keeps its size (opacity
            // only, text stays non-empty) so the footer geometry never jumps.
            opacity: GlobalConfig.missionControl.sequentialNumbering ? 1 : 0
            text: WorkspaceGroups.labelFor(String(root.modelData))
            color: {
                if (root.isDropHovered)
                    return Colours.palette.tertiary;
                if (root.isActive)
                    return Colours.palette.primary;
                return Colours.palette.onSurfaceVariant;
            }
            font: Tokens.font.label.small

            Behavior on color {
                CAnim {}
            }
        }
    }
}
