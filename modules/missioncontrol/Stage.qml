pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services

// Every window keeps one persistent tile, so switching workspace crossfades
// between textures that already exist
Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property real progress
    property Item blurred: null
    property HyprlandToplevel hoveredWin: null
    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property string activeWs: monitor?.activeWorkspace?.address ?? ""
    readonly property string displayWs: {
        const preview = MissionDrag.stagePreviewWs;
        if (!preview)
            return activeWs;
        const group = WorkspaceGroups.workspaceGroupFor(preview);
        return group && group.name === String(root.monitor?.name ?? "") ? preview : activeWs;
    }
    readonly property bool isPreviewingOther: displayWs !== activeWs
    readonly property real gap: Tokens.padding.large * 2
    readonly property int fadeDuration: Math.max(150, Math.min(200, Tokens.anim.durations.normal))
    readonly property int ringWidth: Math.max(2, Math.round(Tokens.padding.extraSmall / 2))
    readonly property real rounding: Math.max(Tokens.rounding.medium, Number(Hypr.options["decoration:rounding"] ?? 0) || 0)

    signal land

    // Point is in stage coordinates
    function tileAt(px: real, py: real): var {
        let best = null;
        for (let i = 0; i < tiles.count; i++) {
            const t = tiles.itemAt(i);
            // qmllint disable missing-property
            if (t && t.shown && t.contains(t.mapFromItem(root, px, py)) && (!best || t.z >= best.z))
                best = t;
            // qmllint enable missing-property
        }
        return best;
    }

    visible: progress > 0
    opacity: progress
    clip: true

    Component.onCompleted: {
        Hyprland.refreshToplevels();
        MissionDrag.registerHitTester("stage", screen.name, (gx, gy) => {
            if (!root.visible || !root.screenState.missionControl)
                return "";
            const local = root.mapFromItem(null, gx - root.screen.x, gy - root.screen.y);
            return root.contains(local) ? root.displayWs : "";
        });
    }

    Component.onDestruction: MissionDrag.unregisterHitTester("stage", screen.name)

    onVisibleChanged: {
        if (visible)
            Hyprland.refreshToplevels();
    }

    // Ask for the new geometry as soon as the drag ends
    Connections {
        function onFinished(cancelled: bool): void {
            Hyprland.refreshToplevels();
            landFallback.restart();
        }

        target: WindowDrag
    }

    // A window put back where it was reports no change, so land it anyway
    Timer {
        id: landFallback

        interval: 40
        onTriggered: root.land()
    }

    Item {
        id: frame

        anchors.fill: parent
        anchors.margins: root.gap
        scale: 0.97 + 0.03 * root.progress

        Repeater {
            id: tiles

            model: ScriptModel {
                values: root.visible ? Hypr.toplevels.values : []
            }

            AnimatedThumb {
                id: tile

                readonly property bool shown: box.width > 0 && wsAddr === root.displayWs && !ignored
                readonly property bool highlighted: root.hoveredWin ? root.hoveredWin === modelData : Hyprland.activeToplevel === modelData
                // Under a live drag the stage moves the tile itself, by how far the cursor has travelled.
                // It holds its size and picture until the window has landed
                readonly property bool grabbed: WindowDrag.active && !MissionDrag.cloneMorphed && String(modelData.address).replace(/^0x/, "") === WindowDrag.address
                readonly property point cursorInFrame: frame.mapFromItem(null, WindowDrag.x - root.screen.x, WindowDrag.y - root.screen.y)
                property bool holding
                property rect origin

                function settle(): void {
                    if (!holding || WindowDrag.active)
                        return;
                    const from = Qt.rect(x, y, width, height);
                    holding = false;
                    settleFrom(from);
                }

                geom: MissionControlState.scaledRect(ipc, root.screen, frame.width, frame.height)
                frozen: holding
                animate: root.progress === 1 && !holding
                screen: root.screen
                pool: "stage"
                radius: root.rounding
                x: holding ? cursorInFrame.x - origin.width / 2 : box.x
                y: holding ? cursorInFrame.y - origin.height / 2 : box.y
                width: holding ? origin.width : box.width
                height: holding ? origin.height : box.height
                z: (shown ? 2 : 0) + (ipc?.floating ? 1 : 0) + (holding ? 2 : 0)
                opacity: !shown ? 0 : isDragged ? 0.3 : 1
                backdrop: root.blurred
                backdropRect: Qt.rect(root.x + frame.x + x, root.y + frame.y + y, width, height)

                onGrabbedChanged: {
                    if (grabbed) {
                        origin = (geom.width > 0 && geom.height > 0) ? geom : Qt.rect(box.x, box.y, box.width, box.height);
                        holding = true;
                    } else if (MissionDrag.cloneMorphed) {
                        holding = false; // the clone has taken over
                    }
                }

                onGeomChanged: settle()

                // A window that opens while the stage is up pops in, as on the desktop
                onBoxChanged: {
                    if (!settled && root.progress === 1)
                        popin.start();
                }

                Behavior on opacity {
                    NumberAnimation {
                        duration: root.fadeDuration
                        easing.type: Easing.InOutQuad
                    }
                }

                Connections {
                    function onLand(): void {
                        tile.settle();
                    }

                    target: root
                }

                NumberAnimation {
                    id: popin

                    target: tile
                    property: "scale"
                    from: 0.87
                    to: 1
                    duration: 320
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: tile.morphCurve
                }

                Rectangle {
                    anchors.fill: parent
                    z: 1
                    radius: tile.radius
                    color: "transparent"
                    border.width: root.ringWidth
                    border.color: tile.highlighted ? Colours.palette.primary : Qt.darker(Colours.palette.primary, 2.2)

                    Behavior on border.color {
                        CAnim {}
                    }
                }
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        radius: Tokens.rounding.large
        color: Qt.alpha(Colours.palette.tertiary, 0.06)
        border.width: root.ringWidth
        border.color: Colours.palette.tertiary
        opacity: MissionDrag.stageDropHovered ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }
    }

    Rectangle {
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Tokens.padding.extraSmall
        width: previewLabel.implicitWidth + Tokens.padding.small * 2
        height: previewLabel.implicitHeight + Tokens.padding.extraSmall * 1.5
        radius: Tokens.rounding.full
        color: Qt.alpha(Colours.palette.surfaceContainerHigh, 0.72)
        border.width: 1
        border.color: Qt.alpha(Colours.palette.outlineVariant, 0.45)
        visible: root.isPreviewingOther

        StyledText {
            id: previewLabel

            anchors.centerIn: parent
            text: Tr.tr("Workspace %1").arg(WorkspaceGroups.ordinalFor(root.displayWs) || root.displayWs)
            font: Tokens.font.label.small
            color: Colours.palette.onSurfaceVariant
        }
    }
}
