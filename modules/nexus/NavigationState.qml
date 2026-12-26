import "../../utils/scripts/nexus-navigation.js" as Navigation
import QtQuick

QtObject {
    id: root

    property int pageCount
    property int currentPageIdx
    property var subPageIdxStack: []
    property var activeStack: null
    property int navigationRevision
    property string searchAnchor
    property bool switchingPage

    // Only the item actually being popped receives the close notification.
    signal subPageClosed(item: Item)

    function ownsPage(item: Item): bool {
        const stack = activeStack;
        return !!stack && !!item && !switchingPage && !stack.synchronizing && stack.currentItem === item && stack.appliedRevision === navigationRevision;
    }

    function ownsSource(item: Item): bool {
        const page = activeStack?.currentItem ?? null;
        if (!ownsPage(page))
            return false;
        // Shared controls (e.g. NetworkList) can initiate navigation from a page.
        for (let node = item; node; node = node.parent) {
            if (node === page)
                return true;
        }
        return false;
    }

    function navigate(pageIdx: var, path: var, anchor: string): bool {
        if (!Navigation.validPageIndex(pageIdx, pageCount) || !Navigation.validSubPath(path))
            return false;

        if (pageIdx === currentPageIdx && activeStack && !Navigation.validSubPath(path, activeStack.pages.length))
            return false;

        if (pageIdx !== currentPageIdx) {
            // Retire the outgoing stack before publishing the destination.
            activeStack = null;
            switchingPage = true;
            subPageIdxStack = path.slice();
            searchAnchor = anchor;
            currentPageIdx = pageIdx;
            switchingPage = false;
        } else {
            subPageIdxStack = path.slice();
            searchAnchor = anchor;
        }
        // Publish one complete request, including repeated selections of the same anchor.
        navigationRevision++;
        return true;
    }

    function selectPage(pageIdx: var): bool {
        const path = pageIdx === currentPageIdx && activeStack ? subPageIdxStack : [];
        return navigate(pageIdx, path, "");
    }

    function jumpToSetting(pageIdx: var, subPath: var, anchor: string): bool {
        if (!anchor.trim() || !subPath || typeof subPath !== "object" || !Number.isInteger(subPath.length) || subPath.length < 0)
            return false;

        // Search results can expose a Qt sequence rather than a JS Array.
        // Normalize at the runtime boundary; keep cached routes strictly validated.
        return navigate(pageIdx, Array.from(subPath), anchor);
    }

    function openSubPage(idx: var, source: Item): bool {
        if (!ownsSource(source))
            return false;
        return navigate(currentPageIdx, subPageIdxStack.concat([idx]), "");
    }

    function closeSubPages(source: Item, count: int): bool {
        if (!ownsPage(source) || count <= 0 || count > subPageIdxStack.length)
            return false;
        return navigate(currentPageIdx, subPageIdxStack.slice(0, -count), "");
    }

    function matchesAnchor(source: Item, revision: int, anchor: string): bool {
        return !!anchor && revision === navigationRevision && anchor === searchAnchor && ownsPage(source);
    }

    function finishAnchor(source: Item, revision: int, anchor: string): bool {
        if (!matchesAnchor(source, revision, anchor))
            return false;
        searchAnchor = "";
        return true;
    }

    function rejectPath(stack: var, revision: int, actualPath: var): void {
        if (activeStack !== stack || revision !== navigationRevision)
            return;
        subPageIdxStack = actualPath.slice();
        searchAnchor = "";
        navigationRevision++;
    }

    // The popout can also set the initial page directly via a binding.
    onCurrentPageIdxChanged: {
        if (!switchingPage) {
            activeStack = null;
            subPageIdxStack = [];
            searchAnchor = "";
            navigationRevision++;
        }
    }
}
