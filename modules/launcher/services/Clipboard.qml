pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.components

// Ported from Caelestia PR #1298's services/Clipboard.qml. The pinned list
// lives in a small JSON side-file instead of LauncherConfig, which is
// compiled into the caelestia-shell package here and cannot grow new keys.
Singleton {
    id: root

    // Shell state lives in XDG_STATE_HOME (notifs, apps.sqlite, ...); the
    // pin list joins it instead of cluttering .config with runtime files.
    readonly property string pinsPath: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/caelestia/clipboard-pins.json`

    property var history: []
    property var pinnedItems: []

    property ScreenState pasteScreen: null
    property var pasteWindow: null
    property string pasteAddress: ""
    property bool pasteRestored: false

    function loadPinnedItems(): void {
        try {
            const raw = pinsFile.text();
            const parsed = JSON.parse(raw);
            root.pinnedItems = Array.isArray(parsed) ? parsed : [];
        } catch (e) {
            root.pinnedItems = [];
        }
    }

    function savePinnedItems(): void {
        pinsFile.setText(JSON.stringify(root.pinnedItems) + "\n");
    }

    function refresh(): void {
        cliphistProcess.running = true;
    }

    function copyToClipboard(item: var): void {
        root.restore(item, false);
    }

    function restore(item: var, paste: bool): bool {
        const id = String(item.id);
        if (!/^[0-9]+$/.test(id) || copyProcess.running || pasteProcess.running || root.pasteAddress)
            return false;

        const mime = item.mime === "image/jpg" ? "image/jpeg" : item.mime;
        copyProcess.paste = paste;
        copyProcess.preview = item.preview ?? "";
        copyProcess.exec(["bash", "-o", "pipefail", "-c", 'cliphist decode "$1" | wl-copy "${@:2}"', "clipboard-copy", id, ...(item.isImage ? ["--type", mime] : [])]);
        return true;
    }

    function pasteIntoWindow(item: var, screen: ScreenState, window: var): void {
        if (!root.restore(item, true))
            return;
        if (!screen.launcherPasteTarget || !window?.active) {
            root.pasteUnavailable();
            return;
        }
        root.pasteAddress = screen.launcherPasteTarget;
        root.pasteScreen = screen;
        root.pasteWindow = window;
        focusDeadline.restart();
    }

    function clearPaste(): void {
        root.pasteAddress = "";
        root.pasteWindow = null;
        root.pasteScreen = null;
        root.pasteRestored = false;
        focusDeadline.stop();
    }

    function pasteUnavailable(): void {
        root.clearPaste();
        Toaster.toast(Tr.tr("Paste skipped"), Tr.tr("Could not return focus to the original window"), "error");
    }

    function finishPasteWhenReady(): void {
        if (!root.pasteAddress)
            return;
        if (!root.pasteWindow || !root.pasteScreen || Hyprland.activeToplevel?.address !== root.pasteAddress) {
            root.pasteUnavailable();
            return;
        }
        if (root.pasteWindow.active || root.pasteScreen.launcher) {
            if (!focusDeadline.running)
                focusDeadline.start();
            return;
        }
        focusDeadline.stop();
        if (root.pasteRestored) {
            root.clearPaste();
            pasteProcess.running = true;
        }
    }

    // Alt+Enter: open the entry where something can show it — an image in
    // the image viewer, a URL in the browser. Plain text has no home.
    function openItem(item: var): void {
        let target = "";
        if (item.isImage) {
            target = `/tmp/caelestia-clipboard-${item.id}.png`;
            const escapedId = item.id.replace(/'/g, "'\\''");
            openProcess.command = ["sh", "-c", `printf '%s\\t' '${escapedId}' | cliphist decode > '${target}'; xdg-open '${target}'`];
            openProcess.running = true;
            return;
        } else if (item.imageUrl) {
            target = item.imageUrl;
        } else if (/^https?:\/\//.test(item.content.trim())) {
            target = item.content.trim().split(/\s+/)[0];
        }

        if (target === "") {
            Toaster.toast(Tr.tr("Nothing to open"), Tr.tr("Plain text entries can only be copied or pasted"), "info");
            return;
        }
        Quickshell.execDetached(["sh", "-c", `xdg-open '${target.replace(/'/g, "'\\''")}'`]);
    }

    function deleteItem(item: var): void {
        const escapedId = item.id.replace(/'/g, "'\\''");
        deleteProcess.command = ["sh", "-c", `printf '%s' '${escapedId}' | cliphist delete`];
        deleteProcess.running = true;
    }

    function togglePin(item: var): void {
        const index = root.pinnedItems.indexOf(item.id);
        if (index !== -1) {
            // quickshell's JS engine has no Array.toSpliced.
            root.pinnedItems = root.pinnedItems.filter((_, i) => i !== index);
        } else {
            root.pinnedItems = [...root.pinnedItems, item.id];
        }
        savePinnedItems();
        root.refresh();
    }

    function clearAll(category: string): void {
        const itemsToDelete = root.history.filter(item => {
            if (item.isPinned)
                return false;
            if (category === "images")
                return item.isImage;
            if (category === "misc")
                return !item.isImage;
            return true;
        });

        if (itemsToDelete.length === 0) {
            Toaster.toast(Tr.tr("Nothing to clear"), Tr.tr("No non-pinned items in this category"), "info");
            return;
        }

        const deleteCommands = itemsToDelete.map(item => {
            const escapedId = item.id.replace(/'/g, "'\\''");
            return `printf '%s' '${escapedId}' | cliphist delete`;
        }).join('; ');

        deleteProcess.command = ["sh", "-c", deleteCommands];
        deleteProcess.running = true;

        const categoryName = category === "all" ? Tr.tr("All") : category === "images" ? Tr.tr("Images") : Tr.tr("Misc");
        const count = itemsToDelete.length;
        Toaster.toast(Tr.tr("Clipboard cleared"), Tr.tr("%1 %2 item(s) deleted (pinned items preserved)").arg(count).arg(categoryName.toLowerCase()), "delete_sweep");
    }

    function parseClipboardItem(line: string, index: int): var {
        const parts = line.split('\t');
        const id = parts[0] || "";
        const content = parts.slice(1).join('\t') || line;
        const isImage = content.includes("[[ binary data");
        const hasHtmlImage = !isImage && content.includes("<img");
        const isDirectImageUrl = !isImage && !hasHtmlImage && content.match(/^https?:\/\/.*\.(png|jpg|jpeg|gif|webp|bmp)/i);
        // cliphist previews images as "[[ binary data 310 KiB png 1359x675 ]]"
        // — the format is the extension, not a mime type.
        const mime = isImage ? `image/${content.match(/\[\[\s*binary data.*?\s(png|jpe?g|gif|webp|bmp)/i)?.[1]?.toLowerCase() ?? "png"}` : "";

        return {
            id: id,
            content: content,
            preview: isImage ? `${mime.replace("image/", "")} image` : content.substring(0, 100),
            mime: mime,
            isPinned: root.pinnedItems.includes(id),
            isImage: isImage,
            imageUrl: isDirectImageUrl ? content.trim() : "",
            hasImageUrl: hasHtmlImage || isDirectImageUrl,
            needsDecodeForUrl: hasHtmlImage,
            index: index
        };
    }

    Component.onCompleted: {
        loadPinnedItems();
        refresh();
    }

    FileView {
        id: pinsFile

        path: root.pinsPath
        watchChanges: false

        onLoadFailed: {
            // First run: no pins yet, nothing to load.
        }
    }

    Process {
        id: cliphistProcess

        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text) {
                    root.history = text.trim().split('\n').map((line, index) => root.parseClipboardItem(line, index));
                } else {
                    // Empty clipboard - clear history
                    root.history = [];
                }
            }
        }
    }

    Process {
        id: copyProcess

        property string preview: ""
        property bool paste: false

        onExited: exitCode => { // qmllint disable signal-handler-parameters
            if (exitCode !== 0) {
                if (copyProcess.paste)
                    root.clearPaste();
                Toaster.toast(Tr.tr("Copy failed"), Tr.tr("Could not restore the clipboard entry"), "error");
            } else if (!copyProcess.paste) {
                Toaster.toast(Tr.tr("Copied to clipboard"), copyProcess.preview, "content_paste");
            } else if (root.pasteAddress) {
                root.pasteRestored = true;
                root.finishPasteWhenReady();
            }
        }
    }

    Process {
        id: pasteProcess

        command: ["ydotool", "key", "29:1", "47:1", "47:0", "29:0"]
        onExited: exitCode => { // qmllint disable signal-handler-parameters
            if (exitCode !== 0)
                Toaster.toast(Tr.tr("Paste failed"), Tr.tr("Could not send the paste shortcut"), "error");
        }
    }

    Timer {
        id: focusDeadline

        interval: 1000
        onTriggered: root.pasteUnavailable()
    }

    Connections {
        function onActiveChanged(): void {
            root.finishPasteWhenReady();
        }

        function onDestroyed(): void {
            if (root.pasteAddress)
                root.pasteUnavailable();
        }

        target: root.pasteWindow
    }

    Connections {
        function onLauncherChanged(): void {
            if (root.pasteScreen.launcher)
                root.pasteUnavailable();
            else
                root.finishPasteWhenReady();
        }

        target: root.pasteScreen
    }

    Connections {
        function onActiveToplevelChanged(): void {
            root.finishPasteWhenReady();
        }

        target: root.pasteAddress ? Hyprland : null
    }

    Process {
        id: openProcess

        stdout: StdioCollector {}
    }

    Process {
        id: deleteProcess

        stdout: StdioCollector {}
        onExited: root.refresh() // qmllint disable signal-handler-parameters
    }
}
