pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState

    readonly property alias sharedWallpaper: sharedWallpaper
    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property string activeWs: monitor?.activeWorkspace?.address ?? ""

    // Each monitor's overview strip only presents that monitor's own workspaces.
    readonly property var ownGroup: {
        const groups = WorkspaceGroups.groups;
        const mon = root.monitor;
        if (mon) {
            const found = groups.find(g => g.monitor === mon || g.name === String(mon.name ?? ""));
            if (found)
                return found;
        }
        return groups[0] ?? null;
    }

    readonly property real cardGap: Tokens.spacing.medium

    property int cardsVersion: 0
    property var _cards: ({})
    // Offer a new workspace while a dragged window is over this strip
    readonly property bool offerNew: {
        if (!MissionDrag.dragActive || !screenState.missionControl || GlobalConfig.missionControl.dynamicWorkspaces)
            return false;
        const ws = root.ownGroup?.workspaces ?? [];
        if (ws.length > 0 && !WorkspaceGroups.isWorkspaceOccupied(ws[ws.length - 1]))
            return false;
        const p = viewWrap.mapFromItem(root, MissionDrag.cursorPos.x - screen.x, MissionDrag.cursorPos.y - screen.y);
        return viewWrap.contains(p);
    }
    property real _scrollBeforeOffer: 0
    // Keep the focused workspace's card in view. These change again once a new card is laid out
    readonly property Item activeCard: {
        void root.cardsVersion;
        return root.cardItemFor(root.activeWs);
    }
    readonly property real activeCardX: activeCard ? groupItem.x + activeCard.x : -1
    readonly property real activeCardWidth: activeCard?.width ?? 0

    function registerCard(card: var): void {
        if (!card || !card.modelData)
            return;
        root._cards[String(card.modelData)] = card;
        root.cardsVersion++;
    }

    function unregisterCard(card: var): void {
        if (!card)
            return;
        const key = String(card.modelData);
        if (root._cards[key] === card) {
            delete root._cards[key];
            root.cardsVersion++;
        }
    }

    function cardItemFor(ws: string): var {
        if (!ws)
            return null;
        return root._cards[String(ws)] ?? null;
    }

    function cardItemAt(px: real, py: real): var {
        const inView = viewWrap.contains(viewWrap.mapFromItem(root, px, py));
        if (!inView)
            return null;
        for (const key in root._cards) {
            const card = root._cards[key];
            if (card && card.visible && card.contains(card.mapFromItem(root, px, py)))
                return card;
        }
        return null;
    }

    function cardAt(px: real, py: real): string {
        if (offerNew && newCard.contains(newCard.mapFromItem(root, px, py)))
            return "new";
        const card = root.cardItemAt(px, py);
        return card ? String(card.modelData) : "";
    }

    function switchTo(ws: string, targetMonitor: var): void {
        if (!ws)
            return;
        if (ws === root.activeWs && targetMonitor && root.monitor && targetMonitor.name === root.monitor.name) {
            root.screenState.missionControl = false;
            return;
        }
        WorkspaceGroups.activateWorkspace(ws, targetMonitor);
    }

    function followActive(): void {
        if (!activeCard || viewWrap.dragging || MissionDrag.dragActive || WorkspaceReorder.dragWsFrom !== "")
            return;

        const end = Math.max(0, viewWrap.contentWidth - viewWrap.width);
        const reveal = Math.min(activeCardX - cardGap, Math.max(viewWrap.contentX, activeCardX + activeCardWidth + cardGap - viewWrap.width));
        const target = Math.max(0, Math.min(end, reveal));

        followAnim.stop();
        if (!screenState.missionControl) {
            viewWrap.contentX = target;
        } else if (target !== viewWrap.contentX) {
            followAnim.to = target;
            followAnim.start();
        }
    }

    focus: screenState.missionControl

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Shift) {
            MissionControlState.setQmlShift(true);
        } else if (event.key === Qt.Key_Escape) {
            if (MissionDrag.dragActive && MissionDrag.dragSource !== "external")
                MissionDrag.cancelInternalDrag();
            else
                root.screenState.missionControl = false;
        }
    }

    Keys.onReleased: event => {
        if (event.key === Qt.Key_Shift)
            MissionControlState.setQmlShift(false);
    }

    // Scroll the offer into view if the strip is full, and scroll back when it goes
    onOfferNewChanged: {
        const end = groupItem.x + newCard.x + newCard.width - viewWrap.width;
        if (offerNew)
            _scrollBeforeOffer = viewWrap.contentX;
        const target = offerNew ? Math.max(end, viewWrap.contentX) : _scrollBeforeOffer;
        followAnim.stop();
        if (target !== viewWrap.contentX) {
            followAnim.to = target;
            followAnim.start();
        }
    }

    onActiveCardXChanged: Qt.callLater(root.followActive)
    onActiveCardWidthChanged: Qt.callLater(root.followActive)

    Component.onCompleted: {
        Hyprland.refreshWorkspaces();
        Hyprland.refreshToplevels();
        MissionDrag.registerHitTester("card", screen.name, (gx, gy) => {
                if (!root.visible || !root.screenState.missionControl)
                    return "";
                return root.cardAt(gx - root.screen.x, gy - root.screen.y);
            });
    }

    Component.onDestruction: {
        MissionDrag.unregisterHitTester("card", screen.name);
    }

    Anim {
        id: followAnim

        target: viewWrap
        property: "contentX"
        type: Anim.DefaultEffects
    }

    Connections {
        function onMissionControlChanged(): void {
            if (root.screenState.missionControl)
                Qt.callLater(root.followActive);
        }

        target: root.screenState
    }

    // Single downsampled wallpaper (no blur) shared by all workspace cards
    Image {
        id: sharedWallpaper

        opacity: 0
        height: Math.max(1, viewWrap.height)
        width: height * root.screen.width / Math.max(1, root.screen.height)
        source: MissionControlState.wallpaperIsVideo ? "" : MissionControlState.wallpaperUrl
        sourceSize.height: Math.ceil(height)
        fillMode: Image.PreserveAspectCrop
        cache: true
        asynchronous: true
    }

    Flickable {
        id: viewWrap

        flickableDirection: Flickable.HorizontalFlick
        contentWidth: groupItem.x + groupItem.width + (root.offerNew ? newCard.width + root.cardGap : 0)
        contentHeight: height
        interactive: contentWidth > width && WorkspaceReorder.dragWsFrom === ""
        clip: true

        onContentWidthChanged: Qt.callLater(root.followActive)
        onWidthChanged: Qt.callLater(root.followActive)
        onMovementStarted: followAnim.stop() // the user's scroll wins

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: hintBar.top
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.topMargin: Tokens.padding.medium
        anchors.bottomMargin: Tokens.spacing.extraSmall

        Item {
            id: groupItem

            x: Math.max(0, (viewWrap.width - width) / 2) // centred while it fits
            width: cardsRow.width
            height: viewWrap.height

            // Sits past the last card without moving the others
            NewWorkspaceCard {
                id: newCard

                x: cardsRow.width + root.cardGap
                width: (root.activeCard as WorkspaceCard)?.areaWidth ?? 0
                height: (root.activeCard as WorkspaceCard)?.areaHeight ?? 0
                shown: root.offerNew
            }

            // Workspace cards for this monitor group
            Row {
                id: cardsRow

                x: 0
                y: 0
                height: Math.max(1, groupItem.height)
                spacing: root.cardGap

                Repeater {
                    id: cards

                    model: ScriptModel {
                        values: root.ownGroup?.workspaces ?? []
                    }

                    WorkspaceCard {
                        screen: root.screen
                        strip: root
                        height: cardsRow.height
                    }
                }
            }

            // Layer 2: Flat Hypr.toplevels thumbnails so ScreencopyView survives
            // workspace moves/swaps intact; one flat layer per monitor group.
            Item {
                id: thumbsLayer

                x: cardsRow.x
                y: cardsRow.y
                width: cardsRow.width
                height: cardsRow.height
                z: 2

                Repeater {
                    model: ScriptModel {
                        values: Hypr.toplevels.values
                    }

                    StripThumb {
                        hostCard: {
                            void root.cardsVersion;
                            return root.cardItemFor(String(wsAddr));
                        }
                        screen: root.screen
                        onActivated: root.switchTo(wsAddr, root.monitor)
                    }
                }
            }

            // Layer 3: Card borders, drop halo & Shift 6-dot grip pill drawn
            // above thumbnails (input-transparent)
            Item {
                id: cardOverlays

                x: cardsRow.x
                y: cardsRow.y
                width: cardsRow.width
                height: cardsRow.height
                z: 3
                enabled: false

                Repeater {
                    model: ScriptModel {
                        values: root.ownGroup?.workspaces ?? []
                    }

                    CardOverlay {
                        required property string modelData

                        hostCard: {
                            void root.cardsVersion;
                            return root.cardItemFor(modelData);
                        }
                    }
                }
            }
        }
    }

    StripHints {
        id: hintBar

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: Tokens.padding.medium
        anchors.rightMargin: Tokens.padding.medium
        anchors.bottomMargin: Tokens.padding.extraSmall
    }
}
