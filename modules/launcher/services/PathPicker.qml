pragma Singleton

import "../../../utils/scripts/fuzzysort.js" as Fuzzy
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.utils

Singleton {
    id: root

    property int revision: 0
    property var zoxideEntries: []
    property var baseEntries: []
    property var specFileEntries: []
    property var fdEntries: []
    property string activeFdKey: ""
    property string pendingFdQuery: ""
    property string pendingFdFilter: "all"
    property var pendingFdExts: []
    property double lastBaseRefresh: 0

    readonly property var defaultExcludes: [".git", "node_modules", ".cache", ".local", ".cargo", ".npm", ".mozilla", ".nix-profile", "target", "result", ".venv", "__pycache__", ".direnv", ".devenv", ".stversions"]

    function shellQuote(str: string): string {
        return "'" + String(str).replace(/'/g, "'\\''") + "'";
    }

    function stripPrefix(rawSearch: string): string {
        const prefix = GlobalConfig.launcher.actionPrefix;
        if (rawSearch.startsWith(`${prefix}edit `))
            return rawSearch.slice(`${prefix}edit `.length);
        if (rawSearch.startsWith(`${prefix}term `))
            return rawSearch.slice(`${prefix}term `.length);
        return rawSearch;
    }

    function parseFilterSpec(mode: string, spec: var): var {
        if (mode === "term")
            return {
                filter: "dirs",
                exts: []
            };

        if (mode === "pick" && spec && spec.filter) {
            const raw = String(spec.filter).trim();
            if (raw.startsWith("ext:")) {
                const exts = raw.slice(4).split(",").map(e => e.trim().replace(/^\./, "")).filter(e => /^[A-Za-z0-9_+-]+$/.test(e));
                return {
                    filter: "files",
                    exts
                };
            }
            if (raw === "dirs" || raw === "files" || raw === "all")
                return {
                    filter: raw,
                    exts: []
                };
        }

        return {
            filter: "all",
            exts: []
        };
    }

    function parseSearch(rawSearch: string, mode: string, spec: var): var {
        let text = stripPrefix(rawSearch).trim();
        const baseSpec = parseFilterSpec(mode, spec);
        let filter = baseSpec.filter;
        const exts = baseSpec.exts;
        const sp = GlobalConfig.launcher.specialPrefix;

        if (filter === "all") {
            if (text.startsWith(`${sp}f `)) {
                filter = "files";
                text = text.slice(`${sp}f `.length).trim();
            } else if (text.startsWith(`${sp}d `)) {
                filter = "dirs";
                text = text.slice(`${sp}d `.length).trim();
            }
        }

        return {
            query: text,
            filter,
            exts
        };
    }

    function parentDir(path: string): string {
        const clean = path.length > 1 ? path.replace(/\/+$/, "") : path;
        const idx = clean.lastIndexOf("/");
        return idx > 0 ? clean.slice(0, idx) : "/";
    }

    function iconFor(name: string, isDir: bool): string {
        if (isDir)
            return "folder";

        const dot = name.lastIndexOf(".");
        const ext = dot >= 0 ? name.slice(dot + 1).toLowerCase() : "";
        switch (ext) {
        case "nix":
        case "lua":
        case "qml":
        case "rs":
        case "py":
        case "js":
        case "ts":
        case "tsx":
        case "jsx":
        case "c":
        case "h":
        case "cpp":
        case "hpp":
        case "go":
        case "java":
        case "sh":
        case "zsh":
        case "fish":
        case "bash":
        case "css":
        case "html":
        case "sql":
            return "code";
        case "json":
        case "toml":
        case "yaml":
        case "yml":
        case "xml":
        case "ini":
        case "conf":
        case "kdl":
            return "data_object";
        case "md":
        case "typ":
        case "tex":
        case "txt":
        case "org":
        case "rst":
            return "article";
        case "png":
        case "jpg":
        case "jpeg":
        case "webp":
        case "svg":
        case "gif":
            return "image";
        case "pdf":
            return "picture_as_pdf";
        default:
            return "description";
        }
    }

    function makeEntry(rawPath: string, isDir: bool, isZoxide: bool, zoxideRank: int): var {
        const clean = rawPath.length > 1 ? rawPath.replace(/\/+$/, "") : rawPath;
        const idx = clean.lastIndexOf("/");
        const name = idx >= 0 ? (clean.slice(idx + 1) || "/") : clean;
        const displayPath = Paths.shortenHome(clean);
        const parentDisplay = Paths.shortenHome(parentDir(clean));

        return {
            path: clean,
            name,
            displayPath,
            parentDisplay,
            isDir,
            isZoxide,
            zoxideRank,
            icon: iconFor(name, isDir),
            namePrepared: Fuzzy.prepare(name),
            pathPrepared: Fuzzy.prepare(displayPath)
        };
    }

    function escapeRegex(str: string): string {
        return str.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    }

    function extFlagsFor(exts: var): string {
        if (!exts || exts.length === 0)
            return "";
        return exts.map(e => `-e '${e}'`).join(" ");
    }

    function buildFdScript(filter: string, exts: var): string {
        const excludes = defaultExcludes.map(e => `--exclude '${e}'`).join(" ");
        const extFlags = extFlagsFor(exts);
        let typeFlags = "";
        if (filter === "dirs")
            typeFlags = "--type d";
        else if (filter === "files")
            typeFlags = "--type f";
        else
            typeFlags = "--type d --type f";

        return `
            args=(--hidden --ignore-case --full-path --max-depth 6 --max-results 45 --color never ${typeFlags} ${extFlags} ${excludes})
            if [ -n "\${CAELESTIA_PICKER_IGNORE_FILE:-}" ] && [ -f "$CAELESTIA_PICKER_IGNORE_FILE" ]; then
                args+=(--ignore-file "$CAELESTIA_PICKER_IGNORE_FILE")
            fi
            while IFS= read -r p; do
                [ -z "$p" ] && continue
                if [ -d "$p" ]; then
                    printf 'D\\t%s\\n' "$p"
                else
                    printf 'F\\t%s\\n' "$p"
                fi
            done < <(fd "\${args[@]}" -- "$1" "$2" 2>/dev/null)
        `;
    }

    function reload(mode: string, spec: var): void {
        fdDebounce.stop();
        if (fdProc.running)
            fdProc.running = false;
        if (specFilesProc.running)
            specFilesProc.running = false;
        fdEntries = [];
        specFileEntries = [];
        activeFdKey = "";

        const filterSpec = parseFilterSpec(mode, spec);
        if (filterSpec.filter === "files") {
            const excludes = defaultExcludes.map(e => `--exclude '${e}'`).join(" ");
            const extFlags = extFlagsFor(filterSpec.exts);
            specFilesProc.command = ["bash", "-c", `
                args=(--hidden --max-depth 5 --type f --max-results 50 --color never ${extFlags} ${excludes})
                if [ -n "\${CAELESTIA_PICKER_IGNORE_FILE:-}" ] && [ -f "$CAELESTIA_PICKER_IGNORE_FILE" ]; then
                    args+=(--ignore-file "$CAELESTIA_PICKER_IGNORE_FILE")
                fi
                fd "\${args[@]}" . "$HOME" 2>/dev/null
            `];
            specFilesProc.running = true;
        } else {
            if (!zoxideProc.running)
                zoxideProc.running = true;

            const now = Date.now();
            if (!baseDirsProc.running && (baseEntries.length === 0 || now - lastBaseRefresh > 30000))
                baseDirsProc.running = true;
        }

        revision++;
    }

    function updateSearch(rawSearch: string, mode: string, spec: var): void {
        const parsed = parseSearch(rawSearch, mode, spec);
        const q = parsed.query;
        const filter = parsed.filter;
        const exts = parsed.exts;

        if (q.length < 2) {
            fdDebounce.stop();
            if (fdProc.running)
                fdProc.running = false;
            if (fdEntries.length > 0 || activeFdKey !== "") {
                fdEntries = [];
                activeFdKey = "";
                revision++;
            }
            return;
        }

        const key = `${filter}:${exts.join(",")}:${q}`;
        if (key === activeFdKey)
            return;

        pendingFdQuery = q;
        pendingFdFilter = filter;
        pendingFdExts = exts;
        fdDebounce.restart();
    }

    function query(rawSearch: string, mode: string, spec: var): var {
        void revision;

        const parsed = parseSearch(rawSearch, mode, spec);
        const q = parsed.query;
        const filter = parsed.filter;

        const seen = {};
        const pool = [];

        if (filter === "files") {
            for (const entry of specFileEntries) {
                if (!seen[entry.path]) {
                    seen[entry.path] = true;
                    pool.push(entry);
                }
            }
        } else {
            for (const entry of zoxideEntries) {
                if (!seen[entry.path]) {
                    seen[entry.path] = true;
                    pool.push(entry);
                }
            }
            for (const entry of baseEntries) {
                if (!seen[entry.path]) {
                    seen[entry.path] = true;
                    pool.push(entry);
                }
            }
        }

        for (const entry of fdEntries) {
            if (filter === "dirs" && !entry.isDir)
                continue;
            if (filter === "files" && entry.isDir)
                continue;
            if (!seen[entry.path]) {
                seen[entry.path] = true;
                pool.push(entry);
            }
        }

        if (!q)
            return pool.slice(0, 40);

        const results = Fuzzy.go(q, pool, {
            keys: ["namePrepared", "pathPrepared"],
            limit: 40,
            scoreFn: r => {
                const base = Math.max(r[0].score, r[1].score * 0.85);
                if (base <= 0)
                    return 0;
                const zoxideBoost = r.obj.isZoxide ? Math.max(0, 0.08 - r.obj.zoxideRank * 0.002) : 0;
                const dirBoost = r.obj.isDir ? 0.02 : 0;
                return Math.min(1, base * 0.9 + zoxideBoost + dirBoost);
            }
        });

        return results.map(r => r.obj);
    }

    function runTemplate(template: string, entry: var): void {
        if (!template || !entry || !entry.path)
            return;

        const targetPath = entry.path;
        const targetDir = entry.isDir ? targetPath : parentDir(targetPath);
        const name = entry.name || "";

        Quickshell.execDetached(["zoxide", "add", targetDir]);

        const hasPlaceholder = template.includes("{path}") || template.includes("{dir}") || template.includes("{name}");
        if (hasPlaceholder) {
            const expanded = template.split("{path}").join(shellQuote(targetPath)).split("{dir}").join(shellQuote(targetDir)).split("{name}").join(shellQuote(name));
            Quickshell.execDetached({
                command: ["bash", "-c", expanded],
                workingDirectory: targetDir
            });
        } else {
            Quickshell.execDetached({
                command: ["bash", "-c", template, "--", targetPath, targetDir, name],
                workingDirectory: targetDir
            });
        }
    }

    function open(entry: var, mode: string, spec: var, alternate: bool): void {
        if (!entry || !entry.path)
            return;

        if (mode === "pick" && spec) {
            const cmd = alternate ? (spec.altCommand || spec.command) : spec.command;
            runTemplate(cmd, entry);
            return;
        }

        const effectiveMode = alternate ? (mode === "edit" ? "term" : "edit") : mode;
        const targetPath = entry.path;
        const isDir = entry.isDir;
        const targetDir = isDir ? targetPath : parentDir(targetPath);
        const configuredTerm = GlobalConfig.general.apps.terminal;
        const envTerm = Quickshell.env("TERMINAL");
        const terminal = configuredTerm && configuredTerm.length > 0 ? [...configuredTerm] : (envTerm ? [envTerm] : ["foot"]);
        const editor = Quickshell.env("EDITOR") || Quickshell.env("VISUAL") || "vi";

        Quickshell.execDetached(["zoxide", "add", targetDir]);

        if (effectiveMode === "term") {
            Quickshell.execDetached({
                command: terminal,
                workingDirectory: targetDir
            });
        } else {
            const fallbackCmd = isDir ? [...terminal, "-e", editor] : [...terminal, "-e", editor, targetPath];
            const fallbackQuoted = fallbackCmd.map(arg => shellQuote(arg)).join(" ");
            Quickshell.execDetached({
                command: ["bash", "-c", `ed=$(xdg-mime query default text/plain 2>/dev/null); if [ -n "$ed" ]; then exec gtk-launch "$ed" "$1"; else exec ${fallbackQuoted}; fi`, "--", targetPath],
                workingDirectory: targetDir
            });
        }
    }

    function openLiteral(rawSearch: string, mode: string, spec: var, alternate: bool): bool {
        const parsed = parseSearch(rawSearch, mode, spec);
        const text = parsed.query;
        if (!text.startsWith("/") && !text.startsWith("~/"))
            return false;

        const expanded = text.startsWith("~/") ? `${Paths.home}/${text.slice(2)}` : text;
        const isDir = text.endsWith("/");
        open(makeEntry(expanded, isDir, false, 999), mode, spec, alternate);
        return true;
    }

    Timer {
        id: fdDebounce

        interval: 90
        onTriggered: {
            const q = root.pendingFdQuery;
            const filter = root.pendingFdFilter;
            const exts = root.pendingFdExts;
            if (q.length < 2)
                return;

            root.activeFdKey = `${filter}:${exts.join(",")}:${q}`;

            let searchRoot = Paths.home;
            let patternInput = q;
            if (q.startsWith("/") || q.startsWith("~/")) {
                const expanded = q.startsWith("~/") ? `${Paths.home}/${q.slice(2)}` : q;
                const slash = expanded.lastIndexOf("/");
                if (slash > 0) {
                    searchRoot = expanded.slice(0, slash);
                    patternInput = expanded.slice(slash + 1);
                }
            }

            const tokens = patternInput.trim().split(/\s+/).filter(t => t.length > 0).map(t => root.escapeRegex(t));
            const regex = tokens.length > 0 ? tokens.join(".*") : ".";

            if (fdProc.running)
                fdProc.running = false;
            fdProc.command = ["bash", "-c", root.buildFdScript(filter, exts), "--", regex, searchRoot];
            fdProc.running = true;
        }
    }

    Process {
        id: zoxideProc

        command: ["zoxide", "query", "-l"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(l => l.length > 0);
                root.zoxideEntries = lines.map((p, idx) => root.makeEntry(p, true, true, idx));
                root.revision++;
            }
        }
    }

    Process {
        id: baseDirsProc

        command: ["bash", "-c", `
            args=(--hidden --max-depth 3 --type d --color never ${root.defaultExcludes.map(e => `--exclude '${e}'`).join(" ")})
            if [ -n "\${CAELESTIA_PICKER_IGNORE_FILE:-}" ] && [ -f "$CAELESTIA_PICKER_IGNORE_FILE" ]; then
                args+=(--ignore-file "$CAELESTIA_PICKER_IGNORE_FILE")
            fi
            fd "\${args[@]}" . "$HOME" 2>/dev/null
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(l => l.length > 0);
                lines.sort((a, b) => {
                    const da = a.split("/").length;
                    const db = b.split("/").length;
                    return da !== db ? da - db : a.localeCompare(b);
                });
                root.baseEntries = lines.map(p => root.makeEntry(p, true, false, 999));
                root.lastBaseRefresh = Date.now();
                root.revision++;
            }
        }
    }

    Process {
        id: specFilesProc

        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(l => l.length > 0);
                lines.sort((a, b) => {
                    const da = a.split("/").length;
                    const db = b.split("/").length;
                    return da !== db ? da - db : a.localeCompare(b);
                });
                root.specFileEntries = lines.map(p => root.makeEntry(p, false, false, 999));
                root.revision++;
            }
        }
    }

    Process {
        id: fdProc

        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").filter(l => l.length > 0);
                const parsed = [];
                for (const line of lines) {
                    const tab = line.indexOf("\t");
                    if (tab < 0)
                        continue;
                    const isDir = line.slice(0, tab) === "D";
                    const p = line.slice(tab + 1);
                    if (p)
                        parsed.push(root.makeEntry(p, isDir, false, 999));
                }
                root.fdEntries = parsed;
                root.revision++;
            }
        }
    }
}
