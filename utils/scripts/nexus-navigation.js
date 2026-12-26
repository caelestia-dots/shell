.pragma library

function validPageIndex(index, count) {
    return Number.isInteger(index) && index >= 0 && index < count;
}

// Index 0 is the root of a StackView, never a subpage. A route must not cycle.
function validSubPath(path, count = 2147483648) {
    if (!Array.isArray(path))
        return false;

    const seen = new Set();
    for (const index of path) {
        if (!validPageIndex(index, count) || index === 0 || seen.has(index))
            return false;
        seen.add(index);
    }
    return true;
}

function validEntryRoute(entry, groups) {
    if (!entry || !validPageIndex(entry.pageIdx, groups.length))
        return false;
    const group = groups[entry.pageIdx];
    return Array.isArray(group) && group.length > 0 && validSubPath(entry.subPath, group.length);
}

function sharedPrefixLength(current, target) {
    let shared = 0;
    while (shared < current.length && shared < target.length && current[shared] === target[shared])
        shared++;
    return shared;
}

function isCurrentLoad(generation, page, currentGeneration, currentPage) {
    return generation === currentGeneration && page === currentPage;
}

function scrollPosition(rowY, inset, originY, topMargin, contentHeight, bottomMargin, viewportHeight) {
    const minY = originY - topMargin;
    const maxY = Math.max(minY, originY + contentHeight + bottomMargin - viewportHeight);
    return Math.max(minY, Math.min(rowY - inset, maxY));
}
