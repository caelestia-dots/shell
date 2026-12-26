pragma Singleton

import "../../utils/scripts/fzf.js" as Fzf
import "../../utils/scripts/nexus-config.js" as ConfigAccess
import "../../utils/scripts/nexus-navigation.js" as Navigation
import "../../utils/scripts/settings-indexer.js" as SettingsIndexer
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.services
import qs.utils

Singleton {
    id: root

    property bool initializing: true
    property var indexEntries: []
    // Normal search, fuzzy search and translated ranking titles are published together.
    property var searchData: null
    readonly property bool ready: !initializing && searchData !== null && indexEntries.length > 0
    property var highlightCache: ({
            "search": "",
            "keepStopwords": false,
            "tokens": []
        })
    property var foldCache: Object.create(null)
    // Bump when the cached data's shape changes
    readonly property int cacheVersion: 8
    // Keep as a property: qmllint ignores identifiers in template literals and would flag qs.utils as unused
    readonly property string cachePath: Paths.cache + "/settings-index.json"
    property string cacheKey
    readonly property int maxResults: Math.max(1, GlobalConfig.nexus.maxSearchResults)

    function query(search: string, maxNetworksShown: int): list<QtObject> {
        const data = root.searchData;
        if (!data)
            return [];
        const prepared = SettingsIndexer.prepareQuery(search, data.keepStopwords);
        if (prepared.tokens.length === 0)
            return [];

        const all = entries.instances;
        const ranked = SettingsIndexer.rankSnapshot(prepared, data);
        const usable = e => e !== undefined && root.isAvailable(e.anchor, maxNetworksShown);
        const findFuzzy = () => data.finder.find(prepared.phrase).sort(SettingsIndexer.compareFuzzyResults);
        return SettingsIndexer.selectResults(ranked, all, root.maxResults, usable, findFuzzy);
    }

    function isAvailable(anchor: string, maxNetworksShown: int): bool {
        if (anchor.startsWith("ethernet-"))
            return Nmcli.hasAvailableEthernet;
        if (anchor === "network-add-network" || anchor.startsWith("add-network-"))
            return Nmcli.wifiEnabled;
        if (anchor === "network-all-networks")
            return ConfigAccess.hasMoreNetworks(Nmcli.wifiEnabled, Nmcli.networks.length, maxNetworksShown);
        if (anchor === "bluetooth-pair-device")
            return Bluetooth.defaultAdapter?.enabled ?? false;
        return true;
    }

    function highlight(text: string, search: string, colour: color): var {
        const keepStopwords = root.searchData?.keepStopwords ?? false;
        const cache = root.highlightCache;
        if (search !== cache.search || keepStopwords !== cache.keepStopwords) {
            cache.search = search;
            cache.keepStopwords = keepStopwords;
            cache.tokens = SettingsIndexer.splitWords(search, keepStopwords);
        }

        if (cache.tokens.length === 0)
            return {
                text,
                matched: false
            };

        let info = root.foldCache[text];
        if (info === undefined) {
            info = SettingsIndexer.foldWithOffsets(text);
            root.foldCache[text] = info;
        }
        return SettingsIndexer.highlight(text, cache.tokens, String(colour), info);
    }

    function loadIndex(): var {
        const nexusDir = `${Quickshell.shellDir}/modules/nexus`;
        const indexerPaths = [`${Quickshell.shellDir}/utils/scripts/settings-indexer.js`, `${Quickshell.shellDir}/utils/scripts/nexus-config.js`];

        const qmlSources = CUtils.listFiles(nexusDir, ".qml");
        const sources = qmlSources.concat(indexerPaths);

        const fingerprint = CUtils.fileFingerprint(sources);

        root.cacheKey = fingerprint ? `${CUtils.gitRevision}:${fingerprint}` : "";

        const cached = root.cacheKey ? CUtils.readTextFile(root.cachePath) : "";

        if (cached) {
            try {
                const parsed = JSON.parse(cached);

                if (SettingsIndexer.isValidCache(parsed, root.cacheVersion, root.cacheKey)) {
                    const routeIssues = new Set();
                    const groups = SettingsIndexer.parsePageComps(nexusDir, p => CUtils.readTextFile(p), routeIssues);
                    if (routeIssues.size === 0 && parsed.entries.every(entry => Navigation.validEntryRoute(entry, groups)))
                        return parsed;
                    console.warn("SettingsSearcher: cached navigation route is invalid; rebuilding index");
                }
            } catch (e) {
                console.warn("SettingsSearcher: failed to parse cache:", e);
            }
        }

        const data = SettingsIndexer.buildIndex(nexusDir, p => CUtils.readTextFile(p), (dir, suffix) => qmlSources.filter(path => path.startsWith(dir + "/") && path.endsWith(suffix)));

        if (!data.complete) {
            root.cacheKey = "";

            if (data.failedSources.length > 0)
                console.warn(`SettingsSearcher: failed sources: ${data.failedSources.join(", ")}`);

            if (data.missingComponents.length > 0)
                console.warn(`SettingsSearcher: missing page components: ${data.missingComponents.join(", ")}`);

            if (data.registryIssues.length > 0)
                console.warn(`SettingsSearcher: ${data.registryIssues.join("; ")}`);
        }

        // Use the same registry snapshot that produced these entries.
        const usableEntries = data.entries.filter(entry => Navigation.validEntryRoute(entry, data.pageGroups));
        if (usableEntries.length !== data.entries.length) {
            root.cacheKey = "";
            console.warn("SettingsSearcher: ignoring invalid navigation routes");
            data.entries = usableEntries;
        }

        // Do not persist an index if its sources changed during construction.
        if (root.cacheKey) {
            const currentSources = CUtils.listFiles(nexusDir, ".qml").concat(indexerPaths);
            const currentFingerprint = CUtils.fileFingerprint(currentSources);

            if (!SettingsIndexer.isStableFingerprint(fingerprint, currentFingerprint)) {
                root.cacheKey = "";
                console.warn("SettingsSearcher: sources changed during indexing; skipping cache persistence");
            }
        }

        if (data.entries.length === 0)
            console.warn(`SettingsSearcher: no settings found in ${nexusDir}`);
        else
            console.log(`SettingsSearcher: indexed ${data.entries.length} settings (revision ${CUtils.gitRevision || "unknown"})`);

        root.persistIndex(data.entries);

        return data;
    }

    function persistIndex(sourceEntries: var): void {
        // Never persist an empty or incomplete index.
        if (!root.cacheKey || sourceEntries.length === 0)
            return;

        const cache = {
            version: root.cacheVersion,
            key: root.cacheKey,
            entries: sourceEntries
        };

        if (!SettingsIndexer.isValidCache(cache, root.cacheVersion, root.cacheKey)) {
            console.warn("SettingsSearcher: refusing to persist an invalid settings index");
            return;
        }

        const written = CUtils.writeTextFile(root.cachePath, JSON.stringify(cache));

        if (!written)
            console.warn(`SettingsSearcher: failed to persist settings index to ${root.cachePath}`);
    }

    function buildSearch(): void {
        try {
            const data = SettingsIndexer.buildSearchSnapshot(root.indexEntries, text => Tr.trMarked(text), Tr.language);
            data.finder = new Fzf.Finder(data.documents, {
                selector: d => d.text
            });
            root.foldCache = Object.create(null);
            root.highlightCache = {
                search: "",
                keepStopwords: false,
                tokens: []
            };
            root.searchData = data;
        } catch (error) {
            // Do not mix the old language's postings with the new language's titles.
            root.searchData = null;
            console.warn("SettingsSearcher: failed to rebuild localized search:", error);
        }
    }

    Component.onCompleted: {
        try {
            const data = root.loadIndex();

            root.indexEntries = data.entries;
            root.buildSearch();
        } catch (e) {
            console.warn("SettingsSearcher: failed to build settings index:", e);

            root.indexEntries = [];
            root.searchData = null;
        } finally {
            root.initializing = false;
        }
    }

    Connections {
        function onLanguageChanged(): void {
            root.buildSearch();
        }

        target: Tr
    }

    Variants {
        id: entries

        model: root.indexEntries

        SettingEntry {}
    }

    component SettingEntry: QtObject {
        required property var modelData

        readonly property int pageIdx: modelData.pageIdx
        readonly property var subPath: modelData.subPath
        readonly property var crumbIcons: modelData.crumbIcons
        readonly property var crumbLabels: modelData.crumbLabels.map(l => Tr.trMarked(l))
        readonly property string title: SettingsIndexer.cleanLabel(Tr.trMarked(modelData.title))
        readonly property string section: Tr.trMarked(modelData.section ?? "")
        readonly property string subtext: Tr.trMarked(modelData.subtext ?? "")
        readonly property string anchor: modelData.anchor ?? ""
        readonly property string icon: modelData.icon ?? ""

        readonly property string togglePath: modelData.togglePath ?? ""
        readonly property string quickToggleId: ConfigAccess.quickToggleId(anchor)
        // Nexus edits global settings; service actions and monitor overrides remain independent.
        readonly property var toggleValue: {
            if (modelData.toggleGlobal === true)
                return ConfigAccess.readToggle(GlobalConfig, togglePath);
            if (quickToggleId)
                return GlobalConfig.utilities.cards.quickToggles ? ConfigAccess.readQuickToggle(GlobalConfig.utilities.quickToggles, quickToggleId) : undefined;
            switch (anchor) {
            case "services-smart-scheme-mode":
                return LibConfig.smartMode;
            case "services-smart-scheme-flavour":
                return LibConfig.smartFlavour;
            case "style-blur":
                return GlobalConfig.appearance.transparency.enabled ? ConfigAccess.readToggle(GlobalConfig, "appearance.transparency.blurEnabled") : undefined;
            default:
                return undefined;
            }
        }
        readonly property bool isToggle: typeof toggleValue === "boolean"

        function setToggle(value: bool): bool {
            if (!isToggle)
                return false;
            let updated = false;
            if (modelData.toggleGlobal === true) {
                updated = ConfigAccess.writeToggle(GlobalConfig, togglePath, value);
            } else if (quickToggleId) {
                updated = ConfigAccess.writeQuickToggle(GlobalConfig.utilities, quickToggleId, value);
            } else {
                switch (anchor) {
                case "services-smart-scheme-mode":
                    LibConfig.smartMode = value;
                    updated = LibConfig.smartMode === value;
                    break;
                case "services-smart-scheme-flavour":
                    LibConfig.smartFlavour = value;
                    updated = LibConfig.smartFlavour === value;
                    break;
                case "style-blur":
                    updated = GlobalConfig.appearance.transparency.enabled && ConfigAccess.writeToggle(GlobalConfig, "appearance.transparency.blurEnabled", value);
                    break;
                }
            }
            if (!updated)
                console.warn("SettingsSearcher: could not update setting", anchor, togglePath);
            return updated;
        }
    }
}
