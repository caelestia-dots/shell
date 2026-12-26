import "../../utils/scripts/nexus-navigation.js" as Navigation
import QtQuick
import QtQuick.Controls

Item {
    id: root

    required property var nState
    required property var pageComponents
    required property Component placeholderComponent
    property Item currentItem
    property int loadGeneration
    property int attachedGeneration: -1
    readonly property var currentStack: currentItem instanceof StackView ? currentItem : null
    // A created StackView may still be empty: synchronize its latest route
    // before starting the parent page's enter animation.
    readonly property bool ready: !!currentItem && attachedGeneration === loadGeneration && (!currentStack || (nState.activeStack === currentStack && currentStack.appliedRevision === nState.navigationRevision && !currentStack.synchronizing && !currentStack.busy && !currentStack.routeTransitionRunning))
    property bool failed
    property var pendingIncubators: []

    function isCurrentLoad(generation: int, idx: int): bool {
        return Navigation.isCurrentLoad(generation, idx, loadGeneration, nState.currentPageIdx);
    }

    function retirePage(): void {
        attachedGeneration = -1;
        nState.activeStack = null;
        if (currentItem) {
            currentItem.visible = false;
            currentItem.destroy();
            currentItem = null;
        }
    }

    function attachPage(generation: int, idx: int, item: Item): void {
        if (!item)
            return;
        if (!isCurrentLoad(generation, idx)) {
            item.destroy();
            return;
        }

        item.anchors.fill = root;
        currentItem = item;
        if (item instanceof StackView) {
            item.loadFailed.connect(() => { // qmllint disable missing-property
                if (root.currentItem === item)
                    root.showPlaceholder(generation, idx);
            });
            nState.activeStack = item;
        } else if (nState.searchAnchor || nState.subPageIdxStack.length > 0) {
            // Placeholder pages cannot resolve a setting request.
            nState.rejectPath(null, nState.navigationRevision, []);
        }
        item.visible = true;
        attachedGeneration = generation;
    }

    function showPlaceholder(generation: int, idx: int): void {
        if (!isCurrentLoad(generation, idx))
            return;
        loadTimeout.stop();
        retirePage();
        nState.rejectPath(null, nState.navigationRevision, []);
        failed = true;
        let fallback;
        try {
            fallback = placeholderComponent.createObject(root, {
                nState: root.nState,
                visible: false
            });
        } catch (error) {
            console.warn("Nexus: placeholder creation error:", error);
        }
        if (fallback)
            attachPage(generation, idx, fallback);
        else
            console.warn("Nexus: failed to create placeholder page");
    }

    function invalidate(): void {
        loadGeneration++;
        loadTimeout.stop();
        failed = false;
        nState.activeStack = null;
    }

    function expireLoad(generation: int, idx: int): void {
        if (!isCurrentLoad(generation, idx))
            return;
        console.warn("Nexus: timed out loading page", idx);
        // Invalidate the incubator even if it eventually completes.
        invalidate();
        showPlaceholder(loadGeneration, idx);
    }

    function loadPage(idx: int): void {
        invalidate();
        const generation = loadGeneration;
        retirePage();

        const comp = pageComponents[idx] ?? placeholderComponent;
        let incubator;
        try {
            incubator = comp.incubateObject(root, {
                nState: root.nState,
                visible: false
            });
        } catch (error) {
            console.warn("Nexus: failed to incubate page", idx, error);
        }
        if (!incubator) {
            console.warn("Nexus: failed to incubate page", idx);
            showPlaceholder(generation, idx);
            return;
        }

        // Retain pending incubators until their terminal status. A stale object is
        // never made visible or allowed to initialize its subpage stack.
        pendingIncubators.push(incubator);
        const finish = status => {
            if (status !== Component.Ready && status !== Component.Error)
                return;
            const position = root.pendingIncubators.indexOf(incubator);
            if (position >= 0)
                root.pendingIncubators.splice(position, 1);
            if (root.isCurrentLoad(generation, idx))
                loadTimeout.stop();
            if (status === Component.Ready && incubator.object) {
                root.attachPage(generation, idx, incubator.object);
            } else if (root.isCurrentLoad(generation, idx)) {
                console.warn("Nexus: failed to load page", idx);
                root.showPlaceholder(generation, idx);
            }
        };
        if (incubator.status === Component.Loading) {
            incubator.onStatusChanged = finish;
            loadTimeout.generation = generation;
            loadTimeout.pageIdx = idx;
            loadTimeout.restart();
        } else {
            finish(incubator.status);
        }
    }

    Component.onDestruction: {
        if (nState && nState.activeStack === currentItem)
            nState.activeStack = null;
    }

    Timer {
        id: loadTimeout

        property int generation
        property int pageIdx

        interval: 5000
        onTriggered: root.expireLoad(generation, pageIdx)
    }
}
