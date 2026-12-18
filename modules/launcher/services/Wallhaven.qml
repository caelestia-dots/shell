pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.services
import qs.utils

Singleton {
    id: root

    readonly property string apiUrl: "https://wallhaven.cc/api/v1/search"
    readonly property string configPath: `${Paths.config}/wallhaven.json`

    readonly property ListModel resultsModel: ListModel {}
    property var _items: []
    property bool loading: false
    property bool loadingMore: false
    property string error: ""
    property int currentPage: 0
    property int lastPage: 1
    property int totalResults: 0

    property string currentQuery: ""
    property string sorting: "toplist"
    property string categories: "111"
    property string purity: "100"
    property string apiKey: Quickshell.env("WALLHAVEN_API_KEY") || ""

    property var downloadingIds: ({})
    property var downloadedPaths: ({})
    property var localWallpaperSet: ({})

    property int requestSeq: 0

    function rebuildLocalWallpaperSet(): void {
        const next = {};
        const list = Wallpapers.list;
        for (let i = 0; i < list.length; ++i)
            next[list[i].path] = true;
        localWallpaperSet = next;
    }

    function getItem(index: int): var {
        if (index < 0 || index >= _items.length)
            return null;
        return _items[index];
    }

    Component.onCompleted: rebuildLocalWallpaperSet()

    Connections {
        function onListChanged(): void {
            root.rebuildLocalWallpaperSet();
        }

        target: Wallpapers
    }

    function formatFileSize(bytes: int): string {
        if (!bytes || bytes <= 0)
            return "";
        if (bytes < 1024)
            return `${bytes} B`;
        if (bytes < 1024 * 1024)
            return `${(bytes / 1024).toFixed(1)} KB`;
        return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
    }

    function extFromItem(item: var): string {
        const ft = (item.fileType || "").toLowerCase();
        if (ft === "PNG" || ft === "image/png")
            return "png";
        if (ft === "WEBP" || ft === "image/webp")
            return "webp";
        if (item.path) {
            const dotIdx = item.path.lastIndexOf(".");
            if (dotIdx !== -1) {
                const ext = item.path.slice(dotIdx + 1).toLowerCase();
                if (ext === "png" || ext === "jpg" || ext === "jpeg" || ext === "webp")
                    return ext;
            }
        }
        return "jpg";
    }

    function localPathFor(item: var): string {
        if (!item || !item.id)
            return "";
        return `${Paths.wallsdir}/wallhaven-${item.id}.${extFromItem(item)}`;
    }

    function isDownloading(id: string): bool {
        return !!downloadingIds[id];
    }

    function isDownloaded(item: var): bool {
        if (!item || !item.id)
            return false;
        if (downloadedPaths[item.id])
            return true;
        return !!localWallpaperSet[localPathFor(item)];
    }

    function setDownloading(id: string, active: bool): void {
        const next = Object.assign({}, downloadingIds);
        if (active)
            next[id] = true;
        else
            delete next[id];
        downloadingIds = next;
    }

    function markDownloaded(id: string, path: string): void {
        const next = Object.assign({}, downloadedPaths);
        next[id] = path;
        downloadedPaths = next;
    }

    function normalizeItem(raw: var): var {
        const rawType = raw.file_type ?? "";
        let shortType = "IMG";
        if (rawType.includes("png"))
            shortType = "PNG";
        else if (rawType.includes("jpeg") || rawType.includes("jpg"))
            shortType = "JPG";
        else if (rawType.includes("webp"))
            shortType = "WEBP";

        return {
            id: raw.id ?? "",
            url: raw.url ?? "",
            path: raw.path ?? "",
            resolution: raw.resolution ?? `${raw.dimension_x ?? 0}x${raw.dimension_y ?? 0}`,
            dimensionX: raw.dimension_x ?? 0,
            dimensionY: raw.dimension_y ?? 0,
            category: raw.category ?? "general",
            purity: raw.purity ?? "sfw",
            fileType: shortType,
            mimeType: rawType,
            fileSize: raw.file_size ?? 0,
            fileSizeText: formatFileSize(raw.file_size ?? 0),
            thumbLarge: raw.thumbs?.large ?? raw.thumbs?.original ?? raw.path ?? "",
            thumbSmall: raw.thumbs?.small ?? raw.thumbs?.large ?? "",
            thumbOriginal: raw.thumbs?.original ?? raw.path ?? "",
            views: raw.views ?? 0,
            favorites: raw.favorites ?? 0
        };
    }

    function buildSearchUrl(query: string, page: int): string {
        const params = [];
        const trimmed = query.trim();
        if (trimmed)
            params.push(`q=${encodeURIComponent(trimmed)}`);

        params.push(`sorting=${encodeURIComponent(sorting)}`);
        params.push(`categories=${encodeURIComponent(categories)}`);
        params.push(`purity=${encodeURIComponent(purity)}`);
        params.push(`page=${page}`);

        if (apiKey)
            params.push(`apikey=${encodeURIComponent(apiKey)}`);

        return `${apiUrl}?${params.join("&")}`;
    }

    function search(query: string, reset: bool): void {
        if (reset === undefined)
            reset = true;

        const targetPage = reset ? 1 : currentPage + 1;
        if (!reset && (loading || loadingMore || currentPage >= lastPage))
            return;

        const seq = ++requestSeq;
        currentQuery = query;
        error = "";

        if (reset) {
            loading = true;
            loadingMore = false;
            _items = [];
            resultsModel.clear();
            currentPage = 0;
            lastPage = 1;
            totalResults = 0;
        } else {
            loadingMore = true;
        }

        const url = buildSearchUrl(query, targetPage);
        const headers = {
            "User-Agent": `caelestia-shell/${CUtils.version} (+https://github.com/caelestia-dots/shell)`
        };

        Requests.get(url, text => {
            if (seq !== requestSeq)
                return;

            loading = false;
            loadingMore = false;

            let json;
            try {
                json = JSON.parse(text);
            } catch (e) {
                error = Tr.tr("Failed to parse Wallhaven response");
                return;
            }

            if (json.error) {
                error = String(json.error);
                return;
            }

            const items = Array.isArray(json.data) ? json.data.map(normalizeItem) : [];
            if (reset) {
                _items = items;
                resultsModel.clear();
            } else {
                _items = _items.concat(items);
            }
            if (items.length > 0)
                resultsModel.append(items);

            currentPage = json.meta?.current_page ?? targetPage;
            lastPage = json.meta?.last_page ?? targetPage;
            totalResults = json.meta?.total ?? resultsModel.count;
        }, err => {
            if (seq !== requestSeq)
                return;

            loading = false;
            loadingMore = false;
            error = err ? String(err) : Tr.tr("Network error while contacting Wallhaven");
        }, headers);
    }

    function loadNextPage(): void {
        if (!loading && !loadingMore && currentPage < lastPage)
            search(currentQuery, false);
    }

    function download(item: var, applyAfter: bool): void {
        if (!item || !item.id || !item.path)
            return;

        const dest = localPathFor(item);
        if (isDownloaded(item)) {
            if (applyAfter)
                Wallpapers.setWallpaper(dest);
            return;
        }

        if (isDownloading(item.id))
            return;

        setDownloading(item.id, true);

        const proc = downloadProcComponent.createObject(root, {
            wallpaperId: item.id,
            destPath: dest,
            sourceUrl: item.path,
            applyAfter: !!applyAfter
        });
        if (proc)
            proc.running = true;
    }

    FileView {
        path: root.configPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const cfg = JSON.parse(text());
                if (cfg && typeof cfg.apiKey === "string")
                    root.apiKey = cfg.apiKey.trim();
                else
                    root.apiKey = Quickshell.env("WALLHAVEN_API_KEY") || "";
            } catch (e) {
                console.warn("Wallhaven: failed to parse wallhaven.json:", e);
            }
        }
        onLoadFailed: {
            root.apiKey = Quickshell.env("WALLHAVEN_API_KEY") || "";
        }
    }

    Component {
        id: downloadProcComponent

        Process {
            id: proc

            required property string wallpaperId
            required property string destPath
            required property string sourceUrl
            required property bool applyAfter

            command: [
                "sh", "-c",
                "mkdir -p \"$1\" && curl -fsSL -o \"$2.part\" \"$3\" && mv \"$2.part\" \"$2\"",
                "_",
                Paths.wallsdir,
                destPath,
                sourceUrl
            ]

            onExited: (exitCode, exitStatus) => {
                root.setDownloading(proc.wallpaperId, false);
                if (exitCode === 0) {
                    root.markDownloaded(proc.wallpaperId, proc.destPath);
                    Toaster.toast(
                        Tr.tr("Wallpaper downloaded"),
                        Tr.tr("Saved to %1").arg(Paths.shortenHome(proc.destPath)),
                        "download_done",
                        Toast.Success
                    );
                    if (proc.applyAfter)
                        Wallpapers.setWallpaper(proc.destPath);
                } else {
                    Toaster.toast(
                        Tr.tr("Download failed"),
                        Tr.tr("Could not download wallpaper %1").arg(proc.wallpaperId),
                        "error",
                        Toast.Error
                    );
                }
                proc.destroy();
            }
        }
    }
}
