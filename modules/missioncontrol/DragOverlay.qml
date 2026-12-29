pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.services

// Input-transparent overlay above the Mission Control strip, stage, and left taskbar
Item {
    id: root

    required property ShellScreen screen
    required property real stripHeight

    // Floating window clone state
    readonly property bool isExternalMorph: MissionDrag.dragSource === "external" && MissionDrag.cloneMorphed
    readonly property bool isInternalDrag: MissionDrag.dragSource === "strip" || MissionDrag.dragSource === "stage"
    readonly property bool showClone: MissionControlState.activeScreen === screen
        && MissionDrag.draggedToplevel !== null
        && (isExternalMorph || isInternalDrag)

    // Floating workspace reorder card state
    readonly property bool showWsCard: WorkspaceReorder.dragWsFrom !== ""
        && WorkspaceReorder.dragWsScreen === screen.name
        && WorkspaceReorder.dragWsSize.width > 0
        && WorkspaceReorder.dragWsSize.height > 0

    readonly property real cloneScale: 1.294 // +15% then +12.5%
    readonly property real maxCloneH: Math.max(1, stripHeight * 0.68 * cloneScale)
    readonly property real maxCloneW: maxCloneH * (screen.width / Math.max(1, screen.height))

    readonly property size targetSize: {
        const src = MissionDrag.dragInitialSize;
        if (src.width <= 0 || src.height <= 0)
            return Qt.size(maxCloneW, maxCloneH);
        if (MissionDrag.dragSource === "strip")
            return Qt.size(Math.max(1, src.width * cloneScale), Math.max(1, src.height * cloneScale));
        const k = Math.min(maxCloneW / src.width, maxCloneH / src.height, 1);
        const mult = isExternalMorph ? 2 : 1;
        const w = Math.min(screen.width, Math.max(1, src.width * k * mult));
        const h = Math.min(screen.height, Math.max(1, src.height * k * mult));
        return Qt.size(w, h);
    }

    readonly property real startScale: {
        if (!isExternalMorph || targetSize.width <= 0)
            return 1;
        const srcW = MissionDrag.dragInitialSize.width;
        if (srcW <= 0)
            return 1;
        return Math.max(1, Math.min(srcW, screen.width) / targetSize.width);
    }

    property real morphProgress: 1

    anchors.fill: parent
    visible: showClone || showWsCard

    onShowCloneChanged: {
        morphAnim.stop();
        if (showClone && isExternalMorph) {
            morphProgress = 0;
            morphAnim.start();
        } else {
            morphProgress = 1;
        }
    }

    // Crisp ~120-160ms ease-out for size/scale ONLY (position tracks cursor 1:1 with zero easing)
    NumberAnimation {
        id: morphAnim

        target: root
        property: "morphProgress"
        from: 0
        to: 1
        duration: Math.max(120, Math.min(160, Tokens.anim.durations.small))
        easing.type: Easing.OutCubic
    }

    // Fallback cursor tracker & drop catcher if Hyprland cancels the source
    // MouseArea's implicit grab mid-drag during a workspace hover preview switch.
    Timer {
        interval: 8
        repeat: true
        running: root.isInternalDrag && MissionDrag._grabLost && MissionControlState.activeScreen === root.screen
        onTriggered: fallbackCursor.connected = true
    }

    Socket {
        id: fallbackCursor

        path: Hyprland.requestSocketPath
        onConnectedChanged: {
            if (connected) {
                write("j/cursorpos");
                flush();
            }
        }

        parser: SplitParser {
            splitMarker: ""
            onRead: data => {
                fallbackCursor.connected = false;
                if (!MissionDrag.dragActive || !MissionDrag._grabLost)
                    return;
                try {
                    const p = JSON.parse(data);
                    MissionDrag.updateInternalDrag(root.screen, Qt.point(p.x - root.screen.x, p.y - root.screen.y));
                } catch (e) {}
            }
        }
    }

    // Floating window clone
    Loader {
        active: root.showClone
        width: root.targetSize.width
        height: root.targetSize.height
        x: MissionDrag.cursorPos.x - root.screen.x - width * MissionDrag.grabPoint.x
        y: MissionDrag.cursorPos.y - root.screen.y - height * MissionDrag.grabPoint.y
        scale: root.isExternalMorph ? (root.startScale + (1 - root.startScale) * root.morphProgress) : 1
        transformOrigin: Item.Center
        opacity: 1

        sourceComponent: Item {
            WindowThumb {
                anchors.fill: parent
                toplevel: MissionDrag.draggedToplevel
                backdrop: null // solid surfaceContainerHigh base prevents text bleed-through
                screen: root.screen
            }

            Rectangle {
                anchors.fill: parent
                radius: Tokens.rounding.small
                color: "transparent"
                border.width: Math.max(1, Math.round(Tokens.padding.extraSmall / 2))
                border.color: (MissionDrag.hoverWs !== "" || MissionDrag.stageDropHovered) ? Colours.palette.tertiary : Colours.palette.primary
            }
        }
    }

    // Floating workspace card during Shift + Drag workspace reordering
    Loader {
        active: root.showWsCard
        x: WorkspaceReorder.dragWsPos.x - root.screen.x - width / 2
        y: WorkspaceReorder.dragWsPos.y - root.screen.y - height / 2
        width: WorkspaceReorder.dragWsSize.width
        height: WorkspaceReorder.dragWsSize.height

        sourceComponent: Item {
            id: wsDragItem

            anchors.fill: parent
            scale: 1.04
            opacity: 0.92
            transformOrigin: Item.Center

            ClipRect {
                id: wsCardArea

                anchors.fill: parent
                radius: Tokens.rounding.medium
                color: Colours.palette.surfaceContainer

                BlurredWallpaper {
                    id: wallpaper

                    anchors.fill: parent
                }

                Repeater {
                    model: ScriptModel {
                        values: Hypr.toplevelsForWs(WorkspaceReorder.dragWsFrom, GlobalConfig.bar.workspaces.ignoredTags)
                    }

                    WindowThumb {
                        required property HyprlandToplevel modelData
                        readonly property var ipc: modelData.lastIpcObject
                        readonly property rect geom: MissionControlState.scaledRect(ipc, root.screen, wsCardArea.width, wsCardArea.height)

                        toplevel: modelData
                        backdrop: wallpaper.blurred
                        screen: root.screen
                        visible: geom.width > 0 && geom.height > 0
                        x: geom.x
                        y: geom.y
                        z: ipc?.floating ? 1 : 0
                        width: geom.width
                        height: geom.height
                    }
                }

                Rectangle {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottomMargin: Tokens.padding.extraSmall
                    z: 4
                    width: wsNum.implicitWidth + Tokens.padding.small * 2
                    height: wsNum.implicitHeight + Math.max(2, Math.round(Tokens.padding.extraSmall / 2))
                    radius: Tokens.rounding.full
                    color: Qt.alpha(Colours.palette.surfaceContainerHighest, 0.88)

                    StyledText {
                        id: wsNum

                        anchors.centerIn: parent
                        text: WorkspaceGroups.ordinalFor(WorkspaceReorder.dragWsFrom) || WorkspaceReorder.dragWsFrom
                        font: Tokens.font.label.small
                        color: Colours.palette.primary
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    z: 5
                    radius: wsCardArea.radius
                    color: "transparent"
                    border.width: Math.max(2, Math.round(Tokens.padding.extraSmall / 2))
                    border.color: WorkspaceReorder.dragWsTarget !== "" ? Colours.palette.tertiary : Colours.palette.primary
                }
            }
        }
    }
}
