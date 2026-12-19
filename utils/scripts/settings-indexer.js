// Builds the settings search index by reading the nexus page sources line by line. Labels are kept
// as marked strings (see plugin/include/util/i18n.hpp), so the entries don't depend on the language.
.pragma library
.import "nexus-config.js" as ConfigAccess

const STOPWORDS = ["a", "an", "and", "are", "for", "in", "not", "of", "on", "or", "out", "the", "to"];

const FIELD_WEIGHT = {
    title: 1.0,
    source: 0.8,
    keywords: 0.7,
    subtext: 0.5,
    section: 0.3,
    breadcrumb: 0.2
};

// Must match util::i18n::doMark without args or plurals
const MARK = "\x01";
const CONTEXT_SEP = "\x04";

function mark(text, context) {
    return MARK + (context ? context + CONTEXT_SEP : "") + text;
}

function unmark(text) {
    if (!text.startsWith(MARK))
        return text;
    const body = text.slice(1);
    return body.slice(body.indexOf(CONTEXT_SEP) + 1);
}

const STR = String.raw`"((?:\\.|[^"\\])*)"`;
const TR_CALL = String.raw`Tr\.(?:tr\(\s*${STR}\s*\)|trCtx\(\s*${STR}\s*,\s*${STR}\s*\))`;

// Decode QML/JS string literals without evaluating source code.
function unescape(text) {
    const escapes = { n: "\n", r: "\r", t: "\t", b: "\b", f: "\f", v: "\v", "0": "\0" };
    return text.replace(/\\(u\{[\da-fA-F]{1,6}\}|u[\da-fA-F]{4}|x[\da-fA-F]{2}|.)/g, (_, value) => {
        if (value.startsWith("u{")) {
            const cp = Number.parseInt(value.slice(2, -1), 16);
            return cp <= 0x10ffff ? String.fromCodePoint(cp) : value;
        }
        if (value.length > 1 && (value[0] === "u" || value[0] === "x"))
            return String.fromCharCode(Number.parseInt(value.slice(1), 16));
        return Object.prototype.hasOwnProperty.call(escapes, value) ? escapes[value] : value;
    });
}

function markedMatch(m, first) {
    if (m[first] !== undefined)
        return mark(unescape(m[first]), "");
    return mark(unescape(m[first + 1]), unescape(m[first + 2]));
}

function cleanLabel(text) {
    return String(text ?? "").replace(/\s*\(%L?[1-9]\d?\)|\s*%L?[1-9]\d?/g, "").trim();
}

const ROW_RE = /^\s*(ToggleRow|SliderRow|SelectRow|StepperRow|NavRow|RowButton|InfoRow|PopupRow|DefaultRow|TextFieldRow)\s*\{/;
const LABEL_RE = new RegExp(String.raw`^\s*(?:label|text):\s*` + TR_CALL);
const ANCHOR_RE = /^\s*settingAnchor:\s*"([^"]+)"/;
const CHECKED_RE = /^\s*checked:\s*GlobalConfig\.([\w.]+)\s*$/;
const ONTOGGLED_RE = /^\s*onToggled:\s*GlobalConfig\.([\w.]+)\s*=\s*checked\s*$/;
const TOGGLE_GUARD_RE = /^\s*(?:enabled|disabled):/;
const ICON_RE = /^\s*icon:\s*"([^"]+)"/;
const SEARCH_ICON_RE = /^\s*searchIcon:\s*"([^"]+)"/;
const SUBTEXT_RE = new RegExp(String.raw`^\s*(?:subtext|status):\s*` + TR_CALL);
const SECTION_RE = /^\s*SectionHeader\s*\{/;

// Use explicit ranges rather than Unicode property escapes (Qt JS compatibility).
const SEPARATORS = /[\s\x21-\x2f\x3a-\x40\x5b-\x60\x7b-\x7e\u00a0-\u00bf\u00d7\u00f7\u060c\u061b\u061f\u2000-\u206f\u3000-\u303f\u30fb]+/;
const COMBINING_MARKS = /[\u0300-\u036f\u1ab0-\u1aff\u1dc0-\u1dff\u20d0-\u20ff\ufe20-\ufe2f\u3099\u309a\uff9e\uff9f]/;

// Fold Latin accents (including Turkish dotless i) and Greek vowel accents,
// not distinctions such as
// Cyrillic й/и or Japanese voiced/unvoiced kana. Keep other scripts canonical.
function fold(text) {
    if (!/[^\x00-\x7f]/.test(text))
        return text.toLowerCase();

    return text.replace(/[\uff01-\uff5e]/g, c => String.fromCharCode(c.charCodeAt(0) - 0xfee0))
        .replace(/[\uff61-\uff9f]+/g, run => run.normalize("NFKC"))
        .normalize("NFD").toLowerCase()
        .replace(/\u0131/g, "i")
        .replace(/([a-z])[\u0300-\u036f]+/g, "$1")
        .replace(/([αεηιουω])[\u0300\u0301\u0342]+/g, "$1")
        .replace(/\u03c2/g, "\u03c3").replace(/\u00df/g, "ss")
        .normalize("NFC");
}

function isSeparator(c) {
    return SEPARATORS.test(c);
}

// Allow prefix lookup from each character in unsegmented CJK runs. This is
// substring search, not a linguistic word segmenter.
function isUnsegmented(c) {
    if (!c)
        return false;
    const cp = c.codePointAt(0);
    return (cp >= 0x3041 && cp <= 0x30ff)
        || (cp >= 0x3400 && cp <= 0x9fff)
        || (cp >= 0xac00 && cp <= 0xd7a3)
        || (cp >= 0xf900 && cp <= 0xfaff)
        || (cp >= 0x20000 && cp <= 0x323af);
}

function keepStopwordsForLanguage(language) {
    return Boolean(language) && !/^en(?:[-_]|$)/i.test(language);
}

function splitWords(text, keepStopwords = false) {
    return splitFoldedWords(fold(text), keepStopwords);
}

function splitFoldedWords(folded, keepStopwords) {
    const words = Array.from(new Set(folded.split(SEPARATORS).filter(w => w.length > 0)));
    if (keepStopwords)
        return words;
    const kept = words.filter(w => !STOPWORDS.includes(w));
    return kept.length > 0 ? kept : words;
}

function tokenize(text, keepStopwords = false) {
    const toks = new Set();
    const add = word => {
        if (!word || (!keepStopwords && STOPWORDS.includes(word)))
            return;
        toks.add(word);
        if (!/[^\x00-\x7f]/.test(word))
            return;
        let offset = 0;
        for (const c of word) {
            if (offset > 0 && isUnsegmented(c))
                toks.add(word.slice(offset));
            offset += c.length;
        }
    };
    for (const word of fold(text).split(/\s+/)) {
        if (!word)
            continue;
        const parts = word.split(SEPARATORS).filter(Boolean);
        for (const p of parts)
            add(p);
        if (parts.length > 1)
            toks.add(parts.join(""));
    }
    return Array.from(toks);
}

// Map each folded UTF-16 unit back to the complete source span. Combining
// sequences and case expansions must not cut a visible character in half.
function joinsHangul(previous, next) {
    return (/[\u1100-\u1112]$/.test(previous) && /^[\u1161-\u1175]$/.test(next))
        || (/[\u1161-\u1175]$/.test(previous) && /^[\u11a8-\u11c2]$/.test(next))
        || (/[\uac00-\ud7a3]$/.test(previous) && (previous.charCodeAt(previous.length - 1) - 0xac00) % 28 === 0
            && /^[\u11a8-\u11c2]$/.test(next));
}

function foldWithOffsets(text) {
    // ASCII case folding preserves one UTF-16 unit per source character.
    if (!/[^\x00-\x7f]/.test(text)) {
        const starts = [];
        const ends = [];
        for (let i = 0; i < text.length; i++) {
            starts.push(i);
            ends.push(i + 1);
        }
        return { folded: text.toLowerCase(), starts, ends };
    }

    const segments = [];
    let offset = 0;
    for (const c of text) {
        const previous = segments[segments.length - 1];
        if (previous && (COMBINING_MARKS.test(c) || joinsHangul(previous.text, c))) {
            previous.text += c;
            previous.end += c.length;
        } else {
            segments.push({ text: c, start: offset, end: offset + c.length });
        }
        offset += c.length;
    }
    let folded = "";
    const starts = [];
    const ends = [];
    for (const segment of segments) {
        const value = fold(segment.text);
        folded += value;
        for (let i = 0; i < value.length; i++) {
            starts.push(segment.start);
            ends.push(segment.end);
        }
    }
    // If an uncommon normalization sequence spans our segments, do not
    // guess its offsets. Search remains functional; only highlighting is skipped.
    return folded === fold(text) ? { folded, starts, ends } : null;
}

function highlight(text, tokens, colour, info = foldWithOffsets(text)) {
    const plain = { text, matched: false };
    if (!info || tokens.length === 0)
        return plain;
    const escape = t => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    const ranges = [];
    let i = 0;
    for (const c of info.folded) {
        if (i === 0 || isSeparator(info.folded[i - 1]) || isUnsegmented(c)) {
            const length = tokens.reduce((max, token) => info.folded.startsWith(token, i) ? Math.max(max, token.length) : max, 0);
            if (length > 0) {
                const start = info.starts[i];
                const end = info.ends[i + length - 1];
                const previous = ranges[ranges.length - 1];
                if (previous && start <= previous.end)
                    previous.end = Math.max(previous.end, end);
                else
                    ranges.push({ start, end });
            }
        }
        i += c.length;
    }
    if (ranges.length === 0)
        return plain;
    let out = "";
    let last = 0;
    for (const range of ranges) {
        out += `${escape(text.slice(last, range.start))}<font color="${colour}">${escape(text.slice(range.start, range.end))}</font>`;
        last = range.end;
    }
    return { text: out + escape(text.slice(last)), matched: true };
}

function discoverFiles(nexusDir, listFiles) {
    const files = Object.create(null);

    for (const p of listFiles(`${nexusDir}/pages`, ".qml")) {
        const name = p.slice(p.lastIndexOf("/") + 1).replace(/\.qml$/, "");
        files[name] = p;
    }

    return files;
}

// These readers support the declarative, line-oriented registry format, not arbitrary QML.
function parsePageRegistry(nexusDir, readLines, registryIssues) {
    const lines = readLines(`${nexusDir}/PageRegistry.qml`);
    const out = [];
    let inArray = false;
    let closed = false;
    let depth = 0;
    let label = null;
    let icon = null;
    for (const line of lines) {
        const s = line.trim();
        if (!inArray) {
            if (/\bpages:\s*\[\s*$/.test(s) && !s.startsWith("//"))
                inArray = true;
            continue;
        }
        if (!s || s.startsWith("//"))
            continue;
        if (depth === 0 && /^\]\s*,?$/.test(s)) {
            closed = true;
            break;
        }
        if (depth === 0) {
            if (s !== "{") {
                registryIssues.add("Unsupported page registry entry");
                // Its slot count is unknown; do not shift the remaining labels.
                return [];
            }
            label = icon = null;
        } else if (depth === 1) {
            const m = LABEL_RE.exec(line);
            if (m && label === null)
                label = markedMatch(m, 1);
            const mi = ICON_RE.exec(line);
            if (mi && icon === null)
                icon = mi[1];
        }
        depth += braceDelta(line);
        if (depth === 0) {
            if (label === null)
                registryIssues.add(`Missing label for page registry entry ${out.length}`);
            // Preserve the positional slot even when the label could not be parsed.
            out.push(label === null ? null : [icon || "tune", label]);
        }
    }
    if (!closed || out.length === 0)
        registryIssues.add("Missing, empty or unclosed pages array");
    return out;
}

function parsePageComps(nexusDir, readFile, registryIssues) {
    const lines = readFile(`${nexusDir}/PageCompRegistry.qml`).split("\n");
    const comps = [];
    let inArray = false;
    let closed = false;
    let depth = 0;
    let current = null;
    let invalid = false;
    let slotStart = 0;
    let stack = false;
    for (const line of lines) {
        const s = line.trim();
        if (!inArray) {
            if (/\bpageComps:\s*\[\s*$/.test(s) && !s.startsWith("//"))
                inArray = true;
            continue;
        }
        if (!s || s.startsWith("//"))
            continue;
        if (depth === 0 && /^\]\s*,?$/.test(s)) {
            closed = true;
            break;
        }
        if (depth === 0) {
            if (s !== "Component {") {
                registryIssues.add("Unsupported page component group");
                // Its slot count is unknown; later page indices cannot be trusted.
                return [];
            }
            current = [];
            invalid = false;
            slotStart = 0;
            stack = false;
        } else if (depth === 1 && s === "StackPage {") {
            if (stack || current.length !== 0)
                invalid = true;
            stack = true;
        } else if (depth === 2 && stack && s === "Component {") {
            slotStart = current.length;
        } else if (depth === 3 && /^}\s*,?$/.test(s)) {
            if (current.length !== slotStart + 1)
                invalid = true;
        } else if (!/^}\s*,?$/.test(s)) {
            const m = /^([A-Z][A-Za-z0-9_]*)\s*\{\s*\}$/.exec(s);
            if (m && ((depth === 1 && !stack) || (depth === 3 && stack)))
                current.push(m[1]);
            else
                invalid = true;
        }
        depth += braceDelta(line);
        if (depth === 0) {
            if (invalid || current.length === 0 || (!stack && current.length !== 1)) {
                registryIssues.add(`Invalid page component group ${comps.length}`);
                // Do not assign shifted subpage positions to a partially parsed group.
                comps.push([]);
            } else {
                comps.push(current);
            }
        }
    }
    if (!closed || comps.length === 0)
        registryIssues.add("Missing, empty or unclosed pageComps array");
    return comps;
}

function discoverInlineComponents(text) {
    const components = new Set();
    const pattern = /^\s*component\s+([A-Z][A-Za-z0-9_]*)\s*:/gm;

    let match;

    while ((match = pattern.exec(text)) !== null)
        components.add(match[1]);

    return components;
}

function dedupCrumbs(labels, icons) {
    const outLabels = [];
    const outIcons = [];
    for (let i = 0; i < labels.length; i++) {
        if (outLabels.length > 0 && outLabels[outLabels.length - 1] === labels[i])
            continue;
        outLabels.push(labels[i]);
        outIcons.push(icons[i]);
    }
    return [outLabels, outIcons];
}


function buildNavMap(nexusDir, files, readFile, readLines, missingComponents, registryIssues, comps) {
    let registry = parsePageRegistry(nexusDir, readLines, registryIssues);
    if (comps.length !== registry.length) {
        registryIssues.add(`Page registry count mismatch: ${registry.length} labels, ${comps.length} groups`);
        // A missing positional entry may shift every subsequent label.
        registry = [];
    }

    const inlineComponents = discoverInlineComponents(
        readFile(`${nexusDir}/PageCompRegistry.qml`)
    );

    for (const names of comps) {
        for (const name of names) {
            if (!inlineComponents.has(name)
                && !Object.prototype.hasOwnProperty.call(files, name))
                missingComponents.add(name);
        }
    }

    const navChildren = {};
    for (const names of comps) {
        for (const name of names) {
            const pf = files[name];
            if (!pf)
                continue;
            let pendingIcon = null;
            let pendingLabel = null;
            let section = "";
            let expectSection = false;
            for (const ln of readLines(pf)) {
                if (SECTION_RE.test(ln)) {
                    expectSection = true;
                    continue;
                }
                const ml = LABEL_RE.exec(ln);
                if (ml) {
                    if (expectSection) {
                        section = markedMatch(ml, 1);
                        expectSection = false;
                    } else {
                        pendingLabel = markedMatch(ml, 1);
                    }
                    continue;
                }
                const mi = ICON_RE.exec(ln);
                if (mi)
                    pendingIcon = mi[1];
                const mo = /openSubPage\((\d+)\)/.exec(ln);
                if (mo) {
                    const pos = parseInt(mo[1], 10);
                    if (!navChildren[name])
                        navChildren[name] = {};
                    navChildren[name][pos] = [pendingIcon || "tune", pendingLabel || "", section];
                    pendingIcon = pendingLabel = null;
                }
            }
        }
    }

    const nav = {};
    for (let topIdx = 0; topIdx < comps.length; topIdx++) {
        const names = comps[topIdx];
        if (names.length === 0)
            continue;
        const main = names[0];
        const [mainIcon, mainLabel] = registry[topIdx] ?? ["tune", main];
        nav[main] = {
            pageIdx: topIdx,
            subPath: [],
            crumbIcons: [mainIcon],
            crumbLabels: [mainLabel]
        };
        const children = Object.assign({}, navChildren[main] ?? {});
        // Pages opened from another page are linked through it, linking them directly gives a wrong path
        const openedViaSubpage = [];
        for (const owner in navChildren) {
            const ownerGroup = comps.find(ns => ns.includes(owner));
            if (!ownerGroup)
                continue;
            for (const kpos in navChildren[owner]) {
                const k = parseInt(kpos, 10);
                if (k < ownerGroup.length)
                    openedViaSubpage.push(ownerGroup[k]);
            }
        }
        // Sub-pages opened from a file that isn't scanned (e.g. EthernetSection.qml) are linked by position
        for (let pos = 1; pos < names.length; pos++) {
            if (!(pos in children) && !openedViaSubpage.includes(names[pos])) {
                let label = names[pos].replace(/(Detail)?Page$/, "");
                label = label.replace(/([a-z])([A-Z])/g, "$1 $2");
                // Ethernet is a real catalog message (also used by EthernetSection),
                // unlike arbitrary labels inferred from component names.
                if (names[pos] === "EthernetDetailPage")
                    label = mark("Ethernet", "");
                children[pos] = [mainIcon, label, ""];
            }
        }
        for (const posKey in children) {
            const pos = parseInt(posKey, 10);
            if (pos >= names.length)
                continue;
            const [icon, label, section] = children[posKey];
            const child = names[pos];
            let labels = [mainLabel].concat(section ? [section] : []).concat([label]);
            let icons = [mainIcon].concat(section ? [icon] : []).concat([icon]);
            [labels, icons] = dedupCrumbs(labels, icons);
            nav[child] = {
                pageIdx: topIdx,
                subPath: [pos],
                crumbIcons: icons,
                crumbLabels: labels
            };
            const grandChildren = navChildren[child] ?? {};
            for (const gposKey in grandChildren) {
                const gpos = parseInt(gposKey, 10);
                if (gpos >= names.length)
                    continue;
                const [gicon, glabel, gsection] = grandChildren[gposKey];
                let glabels = labels.concat(gsection ? [gsection] : []).concat([glabel]);
                let gicons = icons.concat(gsection ? [gicon] : []).concat([gicon]);
                [glabels, gicons] = dedupCrumbs(glabels, gicons);
                nav[names[gpos]] = {
                    pageIdx: topIdx,
                    subPath: [pos, gpos],
                    crumbIcons: gicons,
                    crumbLabels: glabels
                };
            }
        }
    }
    return nav;
}

function braceDelta(line) {
    const code = line.replace(/"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/g, '""').replace(/\/\/.*$/, "");
    let delta = 0;
    for (const c of code) {
        if (c === "{")
            delta++;
        else if (c === "}")
            delta--;
    }
    return delta;
}

function extractSettings(files, nav, readLines) {
    const entries = [];
    for (const comp in nav) {
        const meta = nav[comp];
        const pf = files[comp];
        if (!pf)
            continue;
        const lines = readLines(pf);
        let section = "";
        for (let i = 0; i < lines.length; i++) {
            if (SECTION_RE.test(lines[i])) {
                for (let j = i + 1; j < Math.min(i + 4, lines.length); j++) {
                    const m = LABEL_RE.exec(lines[j]);
                    if (m) {
                        section = markedMatch(m, 1);
                        break;
                    }
                }
            }
            const rowMatch = ROW_RE.exec(lines[i]);
            if (!rowMatch)
                continue;
            const rowType = rowMatch[1];
            let label = null;
            let anchor = null;
            let subtext = null;
            let icon = null;
            let searchIcon = null;
            let checkedPath = null;
            let toggledPath = null;
            let guardedToggle = false;
            // Only the row's own bindings, nested objects are skipped
            let depth = braceDelta(lines[i]);
            for (let j = i + 1; j < lines.length && depth > 0; depth += braceDelta(lines[j]), j++) {
                if (depth > 1)
                    continue;
                if (label === null) {
                    const m = LABEL_RE.exec(lines[j]);
                    if (m)
                        label = markedMatch(m, 1);
                }
                if (anchor === null) {
                    const a = ANCHOR_RE.exec(lines[j]);
                    if (a)
                        anchor = a[1];
                }
                if (subtext === null) {
                    const st = SUBTEXT_RE.exec(lines[j]);
                    if (st)
                        subtext = markedMatch(st, 1);
                }
                if (icon === null) {
                    const ic = ICON_RE.exec(lines[j]);
                    if (ic)
                        icon = ic[1];
                }
                if (searchIcon === null) {
                    const si = SEARCH_ICON_RE.exec(lines[j]);
                    if (si)
                        searchIcon = si[1];
                }
                if (TOGGLE_GUARD_RE.test(lines[j]))
                    guardedToggle = true;
                if (checkedPath === null) {
                    const ch = CHECKED_RE.exec(lines[j]);
                    if (ch)
                        checkedPath = ch[1];
                }
                if (toggledPath === null) {
                    const tg = ONTOGGLED_RE.exec(lines[j]);
                    if (tg)
                        toggledPath = tg[1];
                }
            }
            // Only expose direct, unguarded global boolean bindings as search shortcuts.
            const togglePath = rowType === "ToggleRow" && !guardedToggle
                && checkedPath === toggledPath && ConfigAccess.validTogglePath(checkedPath) ? checkedPath : "";
            if (label && anchor) {
                entries.push({
                    rowType: rowType,
                    pageIdx: meta.pageIdx,
                    subPath: meta.subPath,
                    crumbIcons: meta.crumbIcons,
                    crumbLabels: meta.crumbLabels,
                    trailKey: meta.crumbLabels.join("/"),
                    title: label,
                    anchor: anchor,
                    section: section,
                    subtext: subtext && !/%L?[1-9]\d?/.test(unmark(subtext)) ? subtext : "",
                    togglePath: togglePath,
                    toggleGlobal: togglePath !== "",
                    icon: searchIcon ?? icon ?? (meta.crumbIcons.length > 0 ? meta.crumbIcons[meta.crumbIcons.length - 1] : "")
                });
            }
        }
    }
    return mergeInfoRows(entries);
}

// A section's InfoRows become one entry named after the section, their labels kept as keywords.
// Each row still needs a settingAnchor to be indexed, the entry jumps to the first one.
function mergeInfoRows(entries) {
    const out = [];
    const merged = {};

    for (const entry of entries) {
        const isInfo = entry.rowType === "InfoRow";
        delete entry.rowType;

        if (!isInfo || !entry.section) {
            out.push(entry);
            continue;
        }

        const key = entry.anchor.split("-")[0] + "/" + entry.trailKey + "/" + entry.section;
        const existing = merged[key];
        if (existing === undefined) {
            entry.keywords = [entry.title];
            entry.title = entry.section;
            merged[key] = entry;
            out.push(entry);
        } else {
            existing.keywords.push(entry.title);
        }
    }
    return out;
}

function buildSearch(entries, translate, keepStopwords = false) {
    const inverted = Object.create(null);
    const ranking = Object.create(null);
    // Repeated section, breadcrumb and source labels share tokenization within
    // one build. Do not retain this cache across locale changes.
    const tokenCache = Object.create(null);
    const tokensFor = text => {
        if (tokenCache[text] === undefined)
            tokenCache[text] = tokenize(text, keepStopwords);
        return tokenCache[text];
    };

    for (let idx = 0; idx < entries.length; idx++) {
        const e = entries[idx];

        const keywords = (e.keywords ?? []).filter(Boolean);
        const crumbs = (e.crumbLabels ?? []).filter(Boolean);
        const fields = [
            [cleanLabel(translate(e.title)), FIELD_WEIGHT.title],
            [cleanLabel(unmark(e.title)), FIELD_WEIGHT.source],
            [keywords.map(translate).join(" "), FIELD_WEIGHT.keywords, keywords.map(unmark).join(" ")],
            [translate(e.subtext ?? ""), FIELD_WEIGHT.subtext, unmark(e.subtext ?? "")],
            [translate(e.section ?? ""), FIELD_WEIGHT.section, unmark(e.section ?? "")],
            [crumbs.map(translate).join(" "), FIELD_WEIGHT.breadcrumb, crumbs.map(unmark).join(" ")]
        ];

        const add = (text, weight) => {
            for (const tok of tokensFor(text)) {
                if (!inverted[tok])
                    inverted[tok] = [];
                // Entries are visited in increasing ID order. Only the last
                // posting can be a duplicate for the current entry.
                const postings = inverted[tok];
                if (postings[postings.length - 1] !== idx)
                    postings.push(idx);
                if (!ranking[tok])
                    ranking[tok] = Object.create(null);
                ranking[tok][idx] = Math.max(ranking[tok][idx] ?? 0.0, weight);
            }
        };
        for (const [text, weight, source] of fields) {
            add(text, weight);
            if (source !== undefined && source !== text)
                add(source, weight * FIELD_WEIGHT.source);
        }
    }

    return {
        inverted: inverted,
        ranking: ranking
    };
}


function buildFuzzyDocuments(entries, translate) {
    const docs = [];

    for (let idx = 0; idx < entries.length; idx++) {
        const e = entries[idx];
        const seen = new Set();

        const add = (value, weight) => {
            const text = normalizePhrase(cleanLabel(value));

            if (!text || seen.has(text))
                return;

            seen.add(text);

            docs.push({
                idx: idx,
                text: text,
                weight: weight
            });
        };

        add(translate(e.title), FIELD_WEIGHT.title);
        add(unmark(e.title), FIELD_WEIGHT.source);

        for (const keyword of e.keywords ?? []) {
            if (keyword) {
                add(translate(keyword), FIELD_WEIGHT.keywords);
                add(unmark(keyword), FIELD_WEIGHT.keywords * FIELD_WEIGHT.source);
            }
        }
    }

    return docs;
}


// Derive all locale-dependent data from one translation snapshot. Source
// entries remain untouched; the caller publishes only after the Finder is ready.
function buildSearchSnapshot(entries, translate, language) {
    const translated = Object.create(null);
    const resolve = text => {
        if (!Object.prototype.hasOwnProperty.call(translated, text))
            translated[text] = translate(text);
        return translated[text];
    };
    const keepStopwords = keepStopwordsForLanguage(language);
    const search = buildSearch(entries, resolve, keepStopwords);
    return {
        keepStopwords,
        normalizedTitles: entries.map(entry => normalizePhrase(cleanLabel(resolve(entry.title)))),
        inverted: search.inverted,
        ranking: search.ranking,
        tokenKeys: Object.keys(search.inverted).sort(),
        documents: buildFuzzyDocuments(entries, resolve)
    };
}

function lookup(token, keys, inverted, ranking) {
    const result = Object.create(null);

    let lo = 0;
    let hi = keys.length;

    while (lo < hi) {
        const mid = (lo + hi) >> 1;

        if (keys[mid] < token)
            lo = mid + 1;
        else
            hi = mid;
    }

    for (let k = lo; k < keys.length && keys[k].startsWith(token); k++) {
        const key = keys[k];
        const factor = key === token ? 1 : 0.8;
        const rank = ranking[key] ?? {};

        for (const id of inverted[key]) {
            const weight = (rank[id] ?? 0.1) * factor;

            if (result[id] === undefined || weight > result[id])
                result[id] = weight;
        }
    }

    return result;
}

function normalizePhrase(text) {
    return fold(text).trim().replace(/\s+/g, " ");
}

function normalizedTitleMatchTier(normalized, phrase) {
    if (phrase.length === 0)
        return 0;

    if (normalized === phrase)
        return 3;

    if (normalized.startsWith(phrase))
        return 2;

    let pos = normalized.indexOf(phrase);

    while (pos !== -1) {
        const end = pos + phrase.length;

        const startsAtBoundary = pos === 0
            || isSeparator(normalized[pos - 1])
            || isUnsegmented(String.fromCodePoint(normalized.codePointAt(pos)));

        const endsAtBoundary = end === normalized.length
            || isSeparator(normalized[end])
            || isUnsegmented(String.fromCodePoint(normalized.codePointAt(end)));

        if (startsAtBoundary && endsAtBoundary)
            return 1;

        pos = normalized.indexOf(phrase, pos + 1);
    }

    return 0;
}

function prepareQuery(text, keepStopwords) {
    const folded = fold(text);
    return {
        tokens: splitFoldedWords(folded, keepStopwords),
        phrase: folded.trim().replace(/\s+/g, " ")
    };
}

function rankSnapshot(query, snapshot) {
    const scores = Object.create(null);
    const hitCounts = Object.create(null);

    for (const token of query.tokens) {
        const matches = lookup(token, snapshot.tokenKeys, snapshot.inverted, snapshot.ranking);

        for (const id in matches) {
            scores[id] = (scores[id] ?? 0) + matches[id];
            hitCounts[id] = (hitCounts[id] ?? 0) + 1;
        }
    }

    const candidates = Object.keys(scores)
        .filter(id => hitCounts[id] === query.tokens.length);

    const tiers = Object.create(null);

    for (const id of candidates)
        tiers[id] = normalizedTitleMatchTier(snapshot.normalizedTitles[Number(id)], query.phrase);

    return candidates.sort((a, b) =>
        tiers[b] - tiers[a]
        || scores[b] - scores[a]
        || Number(a) - Number(b)
    );
}

function compareFuzzyResults(a, b) {
    const scoreA = a.score * (a.item.weight ?? 1.0);
    const scoreB = b.score * (b.item.weight ?? 1.0);

    return scoreB - scoreA
        || b.score - a.score
        || a.start - b.start
        || a.item.text.length - b.item.text.length
        || a.item.idx - b.item.idx;
}

function selectResults(ranked, entries, maxResults, usable, findFuzzy) {
    const out = [];

    for (const id of ranked) {
        if (out.length >= maxResults)
            break;

        const entry = entries[Number(id)];
        if (usable(entry))
            out.push(entry);
    }

    if (out.length < Math.min(5, maxResults) && findFuzzy) {
        const seen = new Set(ranked.map(Number));

        for (const r of findFuzzy()) {
            if (out.length >= maxResults)
                break;

            const idx = r.item.idx;
            if (seen.has(idx))
                continue;

            seen.add(idx);

            const entry = entries[idx];
            if (usable(entry))
                out.push(entry);
        }
    }

    return out;
}


function isRecord(value) {
    return value !== null
        && typeof value === "object"
        && !Array.isArray(value);
}

function isValidCacheEntry(entry) {
    if (!isRecord(entry))
        return false;

    if (!Number.isInteger(entry.pageIdx) || entry.pageIdx < 0)
        return false;

    if (!Array.isArray(entry.subPath)
        || !entry.subPath.every(value => Number.isInteger(value) && value >= 0))
        return false;

    if (!Array.isArray(entry.crumbLabels)
        || entry.crumbLabels.length === 0
        || !entry.crumbLabels.every(value => typeof value === "string"))
        return false;

    if (!Array.isArray(entry.crumbIcons)
        || entry.crumbIcons.length !== entry.crumbLabels.length
        || !entry.crumbIcons.every(value => typeof value === "string"))
        return false;

    if (typeof entry.title !== "string" || !entry.title.trim())
        return false;

    if (typeof entry.anchor !== "string" || !entry.anchor.trim())
        return false;

    for (const field of ["trailKey", "section", "subtext", "togglePath", "icon"]) {
        if (entry[field] !== undefined && typeof entry[field] !== "string")
            return false;
    }

    if (entry.toggleGlobal !== undefined
        && typeof entry.toggleGlobal !== "boolean")
        return false;

    if (entry.togglePath) {
        if (entry.toggleGlobal !== true || !ConfigAccess.validTogglePath(entry.togglePath))
            return false;
    } else if (entry.toggleGlobal === true) {
        return false;
    }

    if (entry.keywords !== undefined
        && (!Array.isArray(entry.keywords)
            || !entry.keywords.every(value => typeof value === "string")))
        return false;

    return true;
}


function isValidCache(cache, version, key) {
    if (!isRecord(cache))
        return false;

    if (typeof key !== "string" || key.length === 0)
        return false;

    if (cache.version !== version || cache.key !== key)
        return false;

    if (!Array.isArray(cache.entries) || cache.entries.length === 0)
        return false;

    const anchors = new Set();
    for (const entry of cache.entries) {
        if (!isValidCacheEntry(entry) || anchors.has(entry.anchor))
            return false;
        anchors.add(entry.anchor);
    }
    return true;
}


function isStableFingerprint(before, after) {
    return typeof before === "string"
        && before.length > 0
        && typeof after === "string"
        && before === after;
}

// readFile(path) -> string ("" if unreadable),
// listFiles(dir, suffix) -> recursive absolute paths
function buildIndex(nexusDir, readFile, listFiles) {
    const sourceCache = Object.create(null);
    const lineCache = Object.create(null);
    const failedSources = new Set();
    const missingComponents = new Set();
    const registryIssues = new Set();

    const readSource = path => {
        if (!Object.prototype.hasOwnProperty.call(sourceCache, path)) {
            let text;

            try {
                text = readFile(path);
            } catch (error) {
                text = "";
            }

            if (typeof text !== "string" || !text.trim()) {
                failedSources.add(path);
                text = "";
            }

            sourceCache[path] = text;
        }

        return sourceCache[path];
    };

    const readLines = path => {
        if (!Object.prototype.hasOwnProperty.call(lineCache, path))
            lineCache[path] = readSource(path).split("\n");

        return lineCache[path];
    };

    const files = discoverFiles(nexusDir, listFiles);
    const groups = parsePageComps(nexusDir, readSource, registryIssues);
    const nav = buildNavMap(
        nexusDir,
        files,
        readSource,
        readLines,
        missingComponents,
        registryIssues,
        groups
    );

    const entries = extractSettings(files, nav, readLines);

    return {
        entries: entries,
        pageGroups: groups,
        complete: failedSources.size === 0
            && missingComponents.size === 0
            && registryIssues.size === 0,
        failedSources: Array.from(failedSources).sort(),
        missingComponents: Array.from(missingComponents).sort(),
        registryIssues: Array.from(registryIssues).sort()
    };
}
