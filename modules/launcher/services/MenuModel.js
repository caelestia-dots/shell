// Pure helpers for parsing JSONC menu definitions and merging user overrides
// over the bundled default tree. Kept dependency-free so the logic can be
// tested outside Quickshell as well.

function parseJsonc(text) {
    let out = "";
    let inString = false;
    let escaped = false;

    for (let i = 0; i < text.length; i++) {
        const ch = text[i];
        const next = i + 1 < text.length ? text[i + 1] : "";

        if (inString) {
            out += ch;
            if (escaped) {
                escaped = false;
            } else if (ch === "\\") {
                escaped = true;
            } else if (ch === "\"") {
                inString = false;
            }
            continue;
        }

        if (ch === "\"") {
            inString = true;
            out += ch;
        } else if (ch === "/" && next === "/") {
            i += 2;
            while (i < text.length && text[i] !== "\n")
                i++;
            if (i < text.length)
                out += "\n";
        } else if (ch === "/" && next === "*") {
            out += " ";
            i += 2;
            while (i + 1 < text.length && !(text[i] === "*" && text[i + 1] === "/")) {
                if (text[i] === "\n")
                    out += "\n";
                i++;
            }
            if (i + 1 >= text.length)
                throw new SyntaxError("Unterminated block comment");
            i++;
        } else if (ch === "}" || ch === "]") {
            out = out.replace(/,(\s*)$/, "$1") + ch;
        } else {
            out += ch;
        }
    }

    const tree = JSON.parse(out);
    if (!tree || typeof tree !== "object" || Array.isArray(tree))
        throw new SyntaxError("Expected a menu object");
    return tree;
}

// Merge user entries on top of the bundled defaults. Existing keys are
// shallow-merged so a user can tweak a single field (for example setting
// `enabled: false` or overriding `action`) without copying the full entry.
// New keys from the user file are appended in declaration order.
function mergeTrees(baseTree, userTree) {
    const merged = Object.create(null);
    for (const tree of [baseTree, userTree]) {
        for (const [id, entry] of Object.entries(tree ?? {})) {
            if (entry && typeof entry === "object" && !Array.isArray(entry))
                merged[id] = Object.assign({}, merged[id], entry);
        }
    }
    return merged;
}

function shellQuote(value) {
    return `'${String(value ?? "").replace(/'/g, "'\\''")}'`;
}

function appRows(entries) {
    return entries.slice().sort((a, b) => String(a.name).localeCompare(String(b.name))).map(entry => ({
        type: "app",
        entry,
        icon: entry.icon,
        label: entry.name ?? "",
        desc: entry.comment ?? entry.genericName ?? ""
    }));
}

function conditions(nodes) {
    const set = new Set();
    for (const node of nodes) {
        for (const expr of [node.when, node.checked, node.disabled]) {
            if (expr)
                set.add(expr);
        }
    }
    return [...set];
}

function searchScore(node, needle) {
    const label = (node.label ?? "").toLowerCase();
    const leaf = String(node.id ?? "").split(".").pop().replace(/[._-]+/g, " ");
    const name = [label, leaf, ...(node.aliases ?? [])].join(" ").toLowerCase();
    const description = (node.desc ?? "").toLowerCase().split(/\s+/);
    if (!needle.split(/\s+/).every(t => name.includes(t) || description.includes(t)))
        return null;
    if (label === needle)
        return String(node.id).includes(".") ? 0 : 2;
    if (label.startsWith(needle))
        return 10;
    if (label.includes(needle))
        return 30;
    return name.includes(needle) ? 40 : 60;
}

function allowed(name, options) {
    if (name === "clipboard")
        return options.clipboard;
    if (["logout", "shutdown", "reboot", "poweroff"].includes(name))
        return options.dangerous;
    return true;
}

// Build the visible tree when definitions or guards change, independently of the query.
// A null guard map checks only static availability before a fresh guard pass.
function buildMenu(tree, guards, options) {
    const children = Object.create(null);
    for (const id of Object.keys(tree)) {
        const parent = id.slice(0, Math.max(0, id.lastIndexOf(".")));
        if (!children[parent])
            children[parent] = [];
        if (id)
            children[parent].push(id);
    }

    const routes = Object.create(null);
    function visit(id, path) {
        const node = tree[id];
        if (node.enabled === false || (guards && node.when && !guards[node.when]) || !allowed(node.internal, options))
            return null;
        const disabled = !!node.disabled && guards?.[node.disabled] === true;
        let checked = !!node.checked && guards?.[node.checked] === true;
        if (node.internal === "toggle-idle")
            checked = options.idle;
        if (node.internal === "toggle-dnd")
            checked = options.notifications;

        const type = node.internal ? "internal" : node.action ? "item" : "submenu";
        const row = Object.assign({}, node, {id, type, path, checked, disabled});
        if (type === "submenu" && !disabled) {
            const title = node.title ?? node.label ?? id;
            const breadcrumb = path ? path + " › " + title : title;
            const rows = (children[id] ?? []).map(child => visit(child, breadcrumb)).filter(Boolean);
            if (!rows.length && node.provider !== "apps")
                return null;
            routes[id] = {breadcrumb, rows, provider: node.provider};
        }
        return row;
    }
    routes[""] = {breadcrumb: "", rows: (children[""] ?? []).map(id => visit(id, "")).filter(Boolean)};
    return routes;
}

function rowsFor(routes, route, query, searchApps) {
    const current = routes[route];
    if (!current)
        return [];
    const needle = query.trim().toLowerCase();
    if (current.provider === "apps")
        return appRows(searchApps(needle));
    if (!needle)
        return current.rows;

    const direct = [];
    const nested = [];
    function search(rows, results) {
        for (const row of rows) {
            const score = searchScore(row, needle);
            if (score !== null)
                results.push({score, row: Object.assign({}, row, {desc: row.path || row.desc})});
            const submenu = routes[row.id];
            if (submenu?.provider === "apps") {
                for (const app of appRows(searchApps(needle))) {
                    const appScore = searchScore(app, needle);
                    if (appScore !== null)
                        nested.push({score: appScore, row: app});
                }
            } else if (submenu) {
                search(submenu.rows, nested);
            }
        }
    }
    search(current.rows, direct);
    function ranked(matches) {
        return matches.sort((a, b) => a.score - b.score).map(match => match.row);
    }
    const rows = ranked(direct);
    if (direct.length && nested.length)
        rows.push({type: "separator"});
    return rows.concat(ranked(nested));
}
