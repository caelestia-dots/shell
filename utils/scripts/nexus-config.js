.pragma library

// Search shortcuts only support direct, global boolean settings. Do not interpret
// arbitrary expressions or traverse JavaScript prototype properties.
function validTogglePath(path) {
    if (typeof path !== "string")
        return false;
    const parts = path.split(".");
    return parts.length >= 2 && parts.every(part => /^[A-Za-z_][A-Za-z0-9_]*$/.test(part)
        && part !== "__proto__" && part !== "constructor" && part !== "prototype");
}

// Resolve through the settings schema, not just through arbitrary QObject properties.
// Keep the property reads inside the caller's binding so config notifications remain live.
function resolveToggle(root, path) {
    if (!validTogglePath(path))
        return null;
    const parts = path.split(".");
    let node = root;
    try {
        for (let i = 0; i < parts.length; i++) {
            const key = parts[i];
            if (!node || typeof node.descriptorFor !== "function")
                return null;
            const value = node[key];
            if (value === undefined || value === null)
                return null;
            const descriptor = node.descriptorFor(key);
            if (!descriptor || descriptor.key !== key)
                return null;
            if (i === parts.length - 1) {
                if (descriptor.isNode || descriptor.type !== "bool" || typeof value !== "boolean")
                    return null;
                return { node, key, value };
            }
            if (!descriptor.isNode)
                return null;
            node = value;
        }
    } catch (error) {
        return null;
    }
    return null;
}

function readToggle(root, path) {
    return resolveToggle(root, path)?.value;
}

// Returns whether the requested value is present in memory, not a disk-save acknowledgement.
function writeToggle(root, path, value) {
    if (typeof value !== "boolean")
        return false;
    const target = resolveToggle(root, path);
    if (!target)
        return false;
    if (target.value === value)
        return true;
    try {
        target.node[target.key] = value;
        return target.node[target.key] === value;
    } catch (error) {
        return false;
    }
}

function networkLimit(value) {
    return Number.isInteger(value) && value > 0 ? value : 0;
}

function hasMoreNetworks(wifiEnabled, count, limit) {
    const normalized = networkLimit(limit);
    return wifiEnabled && normalized > 0 && count > normalized;
}
