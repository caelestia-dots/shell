pragma Singleton

import Quickshell
import Caelestia.Config
import Caelestia.Services

Singleton {
    id: root

    readonly property var uiThemes: FontCatalogue.uiThemes
    readonly property var monoThemes: FontCatalogue.monoThemes
    readonly property string uiFont: GlobalConfig.appearance.font.body.family
    readonly property string monoFont: GlobalConfig.appearance.font.mono.family

    property string lastUiStyleId: ""
    property string lastMonoStyleId: ""

    property bool previewActive: false
    property string previewRole: ""
    property string previewKey: ""

    readonly property var uiEntry: {
        const family = root.uiFont;
        if (root.lastUiStyleId) {
            const preferred = root.uiThemes.find(theme => theme.id === root.lastUiStyleId);
            if (preferred && (preferred.roles?.body ?? preferred.family) === family)
                return preferred;
        }
        return root.uiThemes.find(theme => theme.family === family) ?? FontCatalogue.resolveTheme("ui", family || "GoogleSansFlex");
    }
    readonly property var monoEntry: {
        const family = root.monoFont;
        if (root.lastMonoStyleId) {
            const preferred = root.monoThemes.find(theme => theme.id === root.lastMonoStyleId);
            if (preferred && (preferred.roles?.mono ?? preferred.family) === family)
                return preferred;
        }
        return root.monoThemes.find(theme => theme.family === family) ?? FontCatalogue.resolveTheme("mono", family || "CaskaydiaCove NF");
    }
    readonly property string uiStyle: root.uiEntry?.id ?? ""
    readonly property string monoStyle: root.monoEntry?.id ?? ""

    function _resolveEntry(role: string, value: var): var {
        if (value && typeof value === "object" && value.family)
            return value;
        return FontCatalogue.resolveTheme(role, String(value ?? ""));
    }

    function _applyFamily(role: string, entry: var): void {
        const font = GlobalConfig.appearance.font;
        if (role === "mono") {
            font.mono.family = entry.family;
            return;
        }

        const roles = entry.roles ?? ({});
        const headline = roles.headline ?? entry.family;
        const title = roles.title ?? entry.family;
        const body = roles.body ?? entry.family;
        const label = roles.label ?? entry.family;
        font.headline.family = headline;
        font.title.family = title;
        font.body.family = body;
        font.label.family = label;
        font.clock = headline;
        font.workspaces = label;
    }

    function _clearPreviewState(): void {
        root.previewActive = false;
        root.previewRole = "";
        root.previewKey = "";
    }

    function query(role: string, search: string): var {
        return FontCatalogue.query(role, search);
    }

    function currentForRole(role: string): string {
        return role === "mono" ? root.monoFont : root.uiFont;
    }

    function currentStyleForRole(role: string): string {
        return role === "mono" ? root.monoStyle : root.uiStyle;
    }

    function currentEntryForRole(role: string): var {
        return role === "mono" ? root.monoEntry : root.uiEntry;
    }

    function preview(role: string, value: var): void {
        const entry = root._resolveEntry(role, value);
        if (!entry || !entry.family)
            return;

        const key = entry.id ?? entry.family;
        if (root.previewActive && root.previewRole === role && root.previewKey === key)
            return;

        if (root.previewActive && root.previewRole !== role)
            root.stopPreview();

        if (role === "mono") {
            FontCatalogue.previewMono(String(entry.roles?.mono ?? entry.family));
        } else {
            const roles = entry.roles ?? ({});
            const headline = String(roles.headline ?? entry.family);
            const title = String(roles.title ?? entry.family);
            const body = String(roles.body ?? entry.family);
            const label = String(roles.label ?? entry.family);
            FontCatalogue.previewUi(headline, title, body, label, headline, label);
        }

        root.previewActive = true;
        root.previewRole = role;
        root.previewKey = key;
    }

    function stopPreview(): void {
        if (!root.previewActive)
            return;

        FontCatalogue.clearPreview();
        root._clearPreviewState();
    }

    function setFont(role: string, value: var): void {
        const entry = root._resolveEntry(role, value);
        if (!entry || !entry.family)
            return;

        root._applyFamily(role, entry);
        if (role === "mono")
            root.lastMonoStyleId = entry.id ?? entry.family;
        else
            root.lastUiStyleId = entry.id ?? entry.family;

        if (root.previewActive)
            root.stopPreview();

        const command = GlobalConfig.launcher.fontApplyCommand;
        if (command && command.length > 0)
            Quickshell.execDetached([...command, role, String(entry.id ?? entry.family), String(entry.family)]);
    }
}
