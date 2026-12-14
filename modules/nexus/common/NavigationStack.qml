import "../../../utils/scripts/nexus-navigation.js" as Navigation
import QtQuick
import QtQuick.Controls

StackView {
    id: root

    required property var nState
    default property list<Component> pages
    property var appliedPath: []
    property int appliedRevision: -1
    property bool synchronizing
    property bool baseLoadFailed
    property int routeFadeOutDuration: 150
    property int routeFadeInDuration: 250
    property alias routeFadeOutEasing: routeFadeOut.easing
    property alias routeFadeInEasing: routeFadeIn.easing
    readonly property bool routeTransitionRunning: routeTransition.running
    readonly property bool ownsStack: nState.activeStack === root

    // The original push/pop transitions remain unchanged for one-step routes.
    // Use a single fade pair for an atomic sibling or multi-level change.
    readonly property SequentialAnimation routeTransition: SequentialAnimation {
        onRunningChanged: {
            if (!running)
                root.scheduleSync();
        }

        NumberAnimation {
            id: routeFadeOut

            target: root
            property: "opacity"
            to: 0
            duration: root.routeFadeOutDuration
        }
        ScriptAction {
            script: root.applyRoute(true)
        }
        NumberAnimation {
            id: routeFadeIn

            target: root
            property: "opacity"
            to: 1
            duration: root.routeFadeInDuration
        }
    }
    readonly property Connections navigationConnections: Connections {
        function onNavigationRevisionChanged(): void {
            root.scheduleSync();
        }

        target: root.nState
    }

    signal loadFailed

    function scheduleSync(): void {
        if (ownsStack && !baseLoadFailed && !routeTransitionRunning && appliedRevision !== nState.navigationRevision)
            Qt.callLater(root.synchronize);
    }

    function pushPage(idx: int, operation: int): bool {
        if (!pages[idx])
            return false;
        const previousDepth = depth;
        const item = pushItem(pages[idx], {
            nState: root.nState
        }, operation);
        return !!item && depth === previousDepth + 1;
    }

    function recover(revision: int): void {
        if (!ownsStack)
            return;
        // A failed StackView operation may have changed depth. Rebuild from the root.
        clear(StackView.Immediate);
        appliedPath = [];
        appliedRevision = -1;
        nState.rejectPath(root, revision, []);
        if (!pages[0] || !pushPage(0, StackView.Immediate)) {
            baseLoadFailed = true;
            loadFailed();
        } else {
            normalizeCurrentItem();
        }
    }

    function synchronize(): void {
        if (!ownsStack || busy || synchronizing || baseLoadFailed || routeTransitionRunning)
            return;

        const target = nState.subPageIdxStack;
        if (depth > 0 && depth === appliedPath.length + 1 && Navigation.validSubPath(target, pages.length)) {
            const shared = Navigation.sharedPrefixLength(appliedPath, target);
            const operations = appliedPath.length + target.length - 2 * shared;
            if (operations > 1) {
                // Hide the outgoing page before an atomic multi-step route change.
                // In particular, sibling routes must not expose the common parent.
                routeTransition.start();
                return;
            }
        }
        applyRoute(false);
    }

    function normalizeCurrentItem(): void {
        if (currentItem) {
            // Immediate operations do not run the enter transition, which
            // normally restores these properties on a previously covered page.
            currentItem.opacity = 1;
            currentItem.x = 0;
        }
    }

    function applyRoute(forceImmediate: bool): void {
        if (!ownsStack || busy || synchronizing || baseLoadFailed)
            return;

        synchronizing = true;
        const revision = nState.navigationRevision;
        const target = nState.subPageIdxStack.slice();
        try {
            const initial = depth === 0;
            if (initial && (!pages[0] || !pushPage(0, StackView.Immediate))) {
                baseLoadFailed = true;
                loadFailed();
                return;
            }
            if (initial)
                normalizeCurrentItem();
            if (depth !== appliedPath.length + 1) {
                console.warn("Nexus: stack depth does not match its route; recovering");
                recover(revision);
                return;
            }
            if (!Navigation.validSubPath(target, pages.length)) {
                console.warn("Nexus: invalid subpage route", JSON.stringify(target));
                nState.rejectPath(root, revision, appliedPath);
                return;
            }

            const shared = Navigation.sharedPrefixLength(appliedPath, target);
            const operations = appliedPath.length + target.length - 2 * shared;
            // Initial routes are hidden by the main page loader. Existing
            // multi-step routes are hidden by routeTransition.
            const immediate = forceImmediate || initial || operations !== 1;
            while (appliedPath.length > shared) {
                if (!ownsStack || revision !== nState.navigationRevision)
                    return;
                const previousDepth = depth;
                nState.subPageClosed(currentItem);
                if (!ownsStack || revision !== nState.navigationRevision)
                    return;
                popToIndex(depth - 2, immediate ? StackView.Immediate : StackView.PopTransition);
                if (depth !== previousDepth - 1 || !currentItem) {
                    console.warn("Nexus: failed to pop subpage; recovering");
                    recover(revision);
                    return;
                }
                appliedPath = appliedPath.slice(0, -1);
                if (immediate)
                    normalizeCurrentItem();
            }
            for (let i = shared; i < target.length; i++) {
                if (!ownsStack || revision !== nState.navigationRevision)
                    return;
                if (!pushPage(target[i], immediate ? StackView.Immediate : StackView.PushTransition)) {
                    console.warn("Nexus: failed to open subpage", target[i]);
                    recover(revision);
                    return;
                }
                appliedPath = appliedPath.concat([target[i]]);
                if (immediate)
                    normalizeCurrentItem();
            }
            if (ownsStack && revision === nState.navigationRevision)
                appliedRevision = revision;
        } catch (error) {
            console.warn("Nexus: failed to synchronize navigation:", error);
            try {
                recover(revision);
            } catch (recoveryError) {
                console.warn("Nexus: stack recovery failed:", recoveryError);
                baseLoadFailed = true;
                loadFailed();
            }
        } finally {
            synchronizing = false;
            // A newer request may have arrived during component creation or a close signal.
            if (ownsStack && appliedRevision !== nState.navigationRevision && !busy)
                scheduleSync();
        }
    }

    enabled: ownsStack
    clip: busy

    onOwnsStackChanged: {
        if (!ownsStack)
            routeTransition.stop();
        else {
            opacity = 1;
            scheduleSync();
        }
    }
    onBusyChanged: {
        if (!busy)
            scheduleSync();
    }
}
