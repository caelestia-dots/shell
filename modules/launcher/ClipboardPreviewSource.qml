pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import "services/ClipboardModel.js" as ClipboardModel

Scope {
    id: root

    required property var entry
    readonly property bool hasImage: !failed && (entry?.isImage === true || entry?.hasImageUrl === true)
    property var approvedFor: null
    readonly property string remoteUrl: entry?.hasImageUrl ? decodedSource : ""
    readonly property bool needsApproval: entry?.hasImageUrl === true && ClipboardModel.remoteImage(remoteUrl) && approvedFor !== entry
    readonly property string source: entry?.isImage ? decodedSource : approvedFor === entry && ClipboardModel.remoteImage(remoteUrl) ? remoteUrl : ""
    property bool loading: false
    property bool failed: false
    property string decodedSource: ""
    property int generation: 0

    function startDecode(): void {
        if (!root.loading || decode.generation !== -1)
            return;

        const id = String(root.entry.id);
        if (!/^[0-9]+$/.test(id)) {
            root.loading = false;
            root.failed = true;
            return;
        }

        decode.generation = root.generation;
        decode.exec(["cliphist", "decode", id]);
    }

    function finishDecode(succeeded: bool): void {
        const matches = decode.generation === root.generation;
        decode.generation = -1;
        if (!matches) {
            Qt.callLater(root.startDecode);
            return;
        }

        root.loading = false;
        if (succeeded) {
            if (root.entry.isImage) {
                const mime = root.entry.mime === "image/jpg" ? "image/jpeg" : root.entry.mime || "image/png";
                const payload = CUtils.toBase64(output.data);
                if (payload !== "")
                    root.decodedSource = `data:${mime};base64,${payload}`;
            } else {
                const match = output.text.match(/<img[^>]+src\s*=\s*["']([^"']+)["']/i);
                const url = match?.[1] ?? output.text.trim();
                root.decodedSource = ClipboardModel.remoteImage(url) ? url : "";
            }
        }
        root.failed = root.decodedSource === "";
    }

    onEntryChanged: {
        approvedFor = null;
        generation += 1;
        decodedSource = "";
        failed = false;
        loading = entry?.isImage === true || entry?.hasImageUrl === true;
        if (decode.generation !== -1)
            decode.running = false;
        Qt.callLater(root.startDecode);
    }

    Process {
        id: decode

        property int generation: -1

        stdout: StdioCollector {
            id: output
        }

        onStarted: {
            if (generation !== root.generation)
                running = false;
        }
        onExited: (exitCode, exitStatus) => { // qmllint disable signal-handler-parameters
            root.finishDecode(exitCode === 0 && exitStatus === 0);
        }
        onRunningChanged: {
            // Quickshell emits no exited signal if cliphist could not be started.
            if (!running && generation !== -1)
                root.finishDecode(false);
        }
    }
}
