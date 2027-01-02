pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.components.effects
import qs.services

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property Item sharedWallpaper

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
    // Lagging copy of the workspace list: a removed workspace stays here
    // (exitingWorkspaces) until its card has scaled/faded out, then purges.
    property var displayWorkspaces: []
    property var exitingWorkspaces: []
    property var enteringWorkspaces: []
    property bool stripSettled: false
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
    // Only lean the strip toward NewWorkspaceCard once the cursor is on or past the last card
    readonly property bool nearNew: {
        if (!offerNew)
            return false;
        void root.cardsVersion;
        const ws = root.ownGroup?.workspaces ?? [];
        if (ws.length === 0)
            return false;
        const lastCard = root.cardItemFor(String(ws[ws.length - 1]));
        if (!lastCard)
            return false;
        const p = viewWrap.mapFromItem(root, MissionDrag.cursorPos.x - screen.x, MissionDrag.cursorPos.y - screen.y);
        return p.x + viewWrap.contentX >= groupItem.x + lastCard.x;
    }
    property real _scrollBeforeOffer: 0
    // Drag-only edge autoscroll velocity (px/s), using fadeWidth as the hot zone
    readonly property real edgeScrollVelocity: {
        if (!root.screenState.missionControl || !viewWrap.overflowing || viewWrap.dragging)
            return 0;
        let gx = 0;
        let gy = 0;
        if (MissionDrag.dragActive) {
            gx = MissionDrag.cursorPos.x;
            gy = MissionDrag.cursorPos.y;
        } else if (WorkspaceReorder.dragWsFrom !== "" && WorkspaceReorder.dragWsScreen === root.screen.name) {
            gx = WorkspaceReorder.dragWsPos.x;
            gy = WorkspaceReorder.dragWsPos.y;
        } else {
            return 0;
        }
        const rx = gx - root.screen.x;
        const ry = gy - root.screen.y;
        const p = viewWrap.mapFromItem(root, rx, ry);
        if (rx < 0 || rx > root.width || p.y < 0 || p.y > viewWrap.height)
            return 0;
        const zone = viewWrap.fadeWidth;
        if (zone <= 0)
            return 0;
        const maxScroll = Math.max(0, viewWrap.contentWidth - viewWrap.width);
        const maxSpeed = Math.max(960, viewWrap.width * 0.75);
        if (p.x < zone && viewWrap.contentX > 0.5) {
            const t = Math.max(0, Math.min(1, (zone - p.x) / zone));
            return -maxSpeed * t * t;
        }
        if (p.x > viewWrap.width - zone && viewWrap.contentX < maxScroll - 0.5) {
            const t = Math.max(0, Math.min(1, (p.x - (viewWrap.width - zone)) / zone));
            return maxSpeed * t * t;
        }
        return 0;
    }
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

    function _syncDisplay(): void {
        const target = (root.ownGroup?.workspaces ?? []).map(String);
        const were = root.displayWorkspaces.map(String);
        const exiting = root.exitingWorkspaces.filter(ws => !target.includes(ws));
        let added = 0;
        for (const item of were) {
            if (!target.includes(item) && !exiting.includes(item)) {
                exiting.push(item);
                added++;
            }
        }
        root.exitingWorkspaces = exiting;
        const next = target.slice();
        for (const item of exiting) {
            next.splice(Math.min(were.indexOf(item), next.length), 0, item);
        }
        root.displayWorkspaces = next;
        if (added > 0)
            exitTimer.restart();
        // Cards created after this strip settled animate in (width/scale/
        // fade 1:1, like exits); the initial population does not
        const created = target.filter(ws => !were.includes(ws));
        if (created.length > 0 && root.stripSettled) {
            root.enteringWorkspaces = created;
            enterTimer.restart();
        }
        if (!root.stripSettled && next.length > 0) {
            Qt.callLater(() => {
                if (root.displayWorkspaces.length > 0)
                    root.stripSettled = true;
            });
        }
    }

    function _purgeExiting(): void {
        root.exitingWorkspaces = [];
        root.displayWorkspaces = (root.ownGroup?.workspaces ?? []).map(String);
        Qt.callLater(root.followActive);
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
            if (card && !card.exiting && card.visible && card.contains(card.mapFromItem(root, px, py)))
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
        if (!activeCard || viewWrap.dragging || MissionDrag.dragActive || WorkspaceReorder.dragWsFrom !== "" || root.exitingWorkspaces.length > 0 || root.enteringWorkspaces.length > 0)
            return;

        const end = Math.max(0, viewWrap.contentWidth - viewWrap.width);
        const revealMargin = Math.max(root.cardGap, viewWrap.fadeWidth);
        const reveal = Math.min(activeCardX - revealMargin, Math.max(viewWrap.contentX, activeCardX + activeCardWidth + revealMargin - viewWrap.width));
        const target = Math.max(0, Math.min(end, reveal));

        followAnim.stop();
        if (!screenState.missionControl) {
            viewWrap.contentX = target;
        } else if (target !== viewWrap.contentX) {
            followAnim.to = target;
            followAnim.start();
        }
    }

    function revealScrollFor(card: var, baseScroll: real, maxScroll: real): real {
        if (!card)
            return Math.max(0, Math.min(maxScroll, baseScroll));
        const cardX = groupItem.x + card.x;
        const revealMargin = Math.max(root.cardGap, viewWrap.fadeWidth);
        const reveal = Math.min(cardX - revealMargin, Math.max(baseScroll, cardX + card.width + revealMargin - viewWrap.width));
        return Math.max(0, Math.min(maxScroll, reveal));
    }

    function followHovered(): void {
        if (!MissionDrag.dragActive || root.nearNew || viewWrap.dragging || root.edgeScrollVelocity !== 0)
            return;
        const card = root.cardItemFor(MissionDrag.hoverWs);
        if (!card)
            return;
        const maxScroll = Math.max(0, groupItem.x + groupItem.width - viewWrap.width);
        const target = root.revealScrollFor(card, viewWrap.contentX, maxScroll);
        followAnim.stop();
        if (target !== viewWrap.contentX) {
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

    // Only lean the strip toward NewWorkspaceCard once within one workspace of it;
    // drag exit returns to _scrollBeforeOffer while keeping the hovered card clear.
    onNearNewChanged: {
        if (nearNew)
            _scrollBeforeOffer = viewWrap.contentX;
        if (root.edgeScrollVelocity !== 0)
            return;
        followAnim.stop();
        let target;
        if (nearNew) {
            const end = Math.max(0, groupItem.x + newCard.x + newCard.width - viewWrap.width);
            target = Math.max(end, viewWrap.contentX);
        } else if (MissionDrag.dragActive) {
            const maxScroll = Math.max(0, groupItem.x + groupItem.width - viewWrap.width);
            target = root.revealScrollFor(root.cardItemFor(MissionDrag.hoverWs), _scrollBeforeOffer, maxScroll);
        } else {
            Qt.callLater(root.followActive);
            return;
        }
        if (target !== viewWrap.contentX) {
            followAnim.to = target;
            followAnim.start();
        }
    }

    onActiveCardXChanged: Qt.callLater(root.followActive)
    onActiveCardWidthChanged: Qt.callLater(root.followActive)
    onOwnGroupChanged: root._syncDisplay()

    Component.onCompleted: {
        root._syncDisplay();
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

    // Outlasts the cards' exitT/enterT Behaviors (DefaultEffects, 200ms)
    Timer {
        id: exitTimer

        interval: 230
        onTriggered: root._purgeExiting()
    }

    Timer {
        id: enterTimer

        interval: 230
        onTriggered: {
            root.enteringWorkspaces = [];
            Qt.callLater(root.followActive);
        }
    }

    Anim {
        id: followAnim

        target: viewWrap
        property: "contentX"
        type: Anim.DefaultEffects
    }

    FrameAnimation {
        id: edgeScroller

        running: root.edgeScrollVelocity !== 0
        onTriggered: {
            const maxScroll = Math.max(0, viewWrap.contentWidth - viewWrap.width);
            if (maxScroll <= 0)
                return;
            const dt = Math.min(0.05, frameTime);
            const next = Math.max(0, Math.min(maxScroll, viewWrap.contentX + root.edgeScrollVelocity * dt));
            if (next !== viewWrap.contentX) {
                followAnim.stop();
                viewWrap.contentX = next;
            }
        }
    }

    Connections {
        function onMissionControlChanged(): void {
            if (root.screenState.missionControl)
                Qt.callLater(root.followActive);
        }

        target: root.screenState
    }

    Connections {
        function onHoverWsChanged(): void {
            Qt.callLater(root.followHovered);
        }

        target: MissionDrag
    }

    Flickable {
        id: viewWrap

        readonly property bool overflowing: width > 0 && contentWidth > width + 0.5
        readonly property real fadeWidth: Math.min(width / 4, Tokens.spacing.large * 3)
        readonly property real fadeStop: width > 0 ? Math.min(0.49, fadeWidth / width) : 0
        property real leftFadeOpacity: contentX > 0.5 ? 0 : 1
        property real rightFadeOpacity: contentX < contentWidth - width - 0.5 ? 0 : 1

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

        layer.enabled: root.screenState.missionControl && overflowing
        layer.effect: Mask {
            maskSource: stripFadeMask

            Rectangle {
                id: stripFadeMask

                width: viewWrap.width
                height: viewWrap.height
                visible: false
                layer.enabled: true

                gradient: Gradient {
                    orientation: Gradient.Horizontal

                    GradientStop {
                        position: 0
                        color: Qt.rgba(0, 0, 0, viewWrap.leftFadeOpacity)
                    }
                    GradientStop {
                        position: viewWrap.fadeStop
                        color: Qt.rgba(0, 0, 0, 1)
                    }
                    GradientStop {
                        position: 1 - viewWrap.fadeStop
                        color: Qt.rgba(0, 0, 0, 1)
                    }
                    GradientStop {
                        position: 1
                        color: Qt.rgba(0, 0, 0, viewWrap.rightFadeOpacity)
                    }
                }
            }
        }

        Behavior on leftFadeOpacity {
            Anim {
                type: Anim.SlowEffects
            }
        }

        Behavior on rightFadeOpacity {
            Anim {
                type: Anim.SlowEffects
            }
        }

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
                        values: root.displayWorkspaces
                    }

                    WorkspaceCard {
                        screen: root.screen
                        strip: root
                        height: cardsRow.height
                        exiting: root.exitingWorkspaces.includes(String(modelData))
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
                        values: root.displayWorkspaces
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
