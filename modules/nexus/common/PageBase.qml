pragma ComponentBehavior: Bound

import "../../../utils/scripts/nexus-navigation.js" as Navigation
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.controls
import qs.modules.nexus

ColumnLayout {
    id: root

    required property string title
    required property NexusState nState
    property bool isSubPage
    readonly property int cappedWidth: Math.min(Tokens.sizes.nexus.maxContentWidth, width)
    readonly property alias flickable: flickable
    readonly property int stackStatus: StackView.view ? StackView.status : StackView.Active

    default property Item contentChild

    readonly property bool ownsNavigation: nState.ownsPage(root)
    property bool initialized
    property string lastResolvedAnchor

    function openSubPage(idx: int): void {
        nState.openSubPage(idx, root);
    }

    function closeSubPage(): void {
        nState.closeSubPages(root, 1);
    }

    function scrollTarget(row: Item): real {
        const pos = row.mapToItem(flickable.contentItem, 0, 0);
        const inset = flickable.height * flickable.fadeAmount + Tokens.padding.large;
        return Navigation.scrollPosition(pos.y, inset, flickable.originY, flickable.topMargin, flickable.contentHeight, flickable.bottomMargin, flickable.height);
    }

    function findAnchor(item: Item, anchor: string): Item {
        if (!item || !item.visible)
            return null;
        if (item.settingAnchor !== undefined && item.settingAnchor === anchor) // qmllint disable missing-property
            return item;
        const kids = item.children;
        for (let i = 0; i < kids.length; i++) {
            const found = findAnchor(kids[i], anchor);
            if (found)
                return found;
        }
        return null;
    }

    function applySearchAnchor(): void {
        if (!initialized)
            return;
        scrollRetry.stop();
        scrollAnim.stop();
        if (!ownsNavigation || !nState.searchAnchor)
            return;

        scrollRetry.revision = nState.navigationRevision;
        scrollRetry.anchor = nState.searchAnchor;
        scrollRetry.tries = 0;
        scrollRetry.stableFrames = 0;
        scrollRetry.lastHeight = -1;
        scrollRetry.lastTarget = NaN;
        scrollRetry.lastRowHeight = -1;
        scrollRetry.restart();
    }

    function finishReveal(adjustPosition: bool): void {
        const revision = scrollRetry.revision;
        const anchor = scrollRetry.anchor;
        if (!nState.matchesAnchor(root, revision, anchor))
            return;
        const row = findAnchor(contentChild, anchor);
        if (!row || row.height <= 0) {
            console.warn("Nexus: setting anchor disappeared", anchor);
            nState.finishAnchor(root, revision, anchor);
            return;
        }
        if (adjustPosition) {
            const target = scrollTarget(row);
            if (Number.isFinite(target))
                flickable.contentY = target;
        }
        if (nState.finishAnchor(root, revision, anchor)) {
            lastResolvedAnchor = anchor;
            if (row.flashHighlight !== undefined) // qmllint disable missing-property
                row.flashHighlight(); // qmllint disable missing-property
        }
    }

    function revealAnchor(row: Item, target: real): void {
        if (!nState.matchesAnchor(root, scrollRetry.revision, scrollRetry.anchor))
            return;
        const pos = row.mapToItem(flickable, 0, 0);
        const alreadyVisible = pos.y >= 0 && pos.y + row.height <= flickable.height;
        if ((lastResolvedAnchor === scrollRetry.anchor && alreadyVisible) || Math.abs(target - flickable.contentY) < 1) {
            finishReveal(false);
        } else {
            flickable.cancelFlick();
            scrollAnim.to = target;
            scrollAnim.restart();
        }
    }

    spacing: Tokens.spacing.extraLargeIncreased

    Component.onCompleted: {
        initialized = true;
        applySearchAnchor();
    }
    onOwnsNavigationChanged: applySearchAnchor()

    Anim {
        id: scrollAnim

        target: flickable
        property: "contentY"
        type: Anim.DefaultSpatial
        onFinished: root.finishReveal(true)
    }

    Timer {
        id: scrollRetry

        property int revision: -1
        property string anchor
        property int tries
        property int stableFrames
        property real lastHeight: -1
        property real lastTarget: NaN
        property real lastRowHeight: -1
        readonly property int maxTries: 180

        interval: 16
        repeat: true
        onTriggered: {
            if (!root.nState.matchesAnchor(root, revision, anchor)) {
                stop();
                return;
            }

            tries++;
            // Only the destination page may resolve an anchor. Wait for its
            // transition and async layout, not just a stable content height.
            const row = root.stackStatus === StackView.Active ? root.findAnchor(root.contentChild, anchor) : null;
            if (row && row.height > 0 && flickable.height > 0 && flickable.contentHeight > 0) {
                const target = root.scrollTarget(row);
                const h = flickable.contentHeight;
                if (Number.isFinite(target)) {
                    const unchanged = Math.abs(h - lastHeight) < 0.5 && Math.abs(target - lastTarget) < 0.5 && Math.abs(row.height - lastRowHeight) < 0.5;
                    stableFrames = unchanged ? stableFrames + 1 : 0;
                    lastHeight = h;
                    lastTarget = target;
                    lastRowHeight = row.height;
                    if (stableFrames >= 3 || tries >= maxTries) {
                        stop();
                        root.revealAnchor(row, target);
                        return;
                    }
                }
            } else {
                stableFrames = 0;
            }

            if (tries >= maxTries) {
                stop();
                console.warn("Nexus: setting anchor not found", anchor);
                root.nState.finishAnchor(root, revision, anchor);
            }
        }
    }

    Connections {
        function onNavigationRevisionChanged(): void {
            root.applySearchAnchor();
        }

        target: root.nState
    }

    MouseArea { // Prevent clicks from reaching flickable
        z: 1
        implicitWidth: header.implicitWidth
        implicitHeight: header.implicitHeight - Layout.bottomMargin
        Layout.bottomMargin: -flickable.topMargin // Extra height to block clicks on flickable top margin
        onClicked: focus = true

        RowLayout {
            id: header

            spacing: Tokens.spacing.largeIncreased

            Loader {
                visible: active
                active: root.isSubPage
                asynchronous: true
                sourceComponent: IconButton {
                    icon: "arrow_back"
                    font: Tokens.font.icon.medium
                    type: IconButton.Tonal
                    isRound: true
                    inactiveColour: Colours.tPalette.surfaceContainerHigh
                    inactiveOnColour: Colours.palette.onSurfaceVariant
                    onClicked: root.closeSubPage()
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: root.title
                font: Tokens.font.title.large
                elide: Text.ElideRight
            }
        }
    }

    VerticalFadeFlickable {
        id: flickable

        Layout.fillWidth: true
        Layout.fillHeight: true

        Layout.topMargin: -topMargin
        topMargin: Tokens.padding.large
        bottomMargin: Tokens.padding.extraLarge

        contentHeight: root.contentChild?.implicitHeight ?? 0
        contentItem.children: [root.contentChild]

        TapHandler {
            onTapped: flickable.focus = true
        }
    }
}
