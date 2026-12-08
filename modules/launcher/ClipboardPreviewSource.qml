pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    required property var entry
    readonly property bool hasImage: !failed && (entry?.isImage === true || entry?.hasImageUrl === true)
    readonly property string source: decodedSource || entry?.imageUrl || ""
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
        decode.finished = false;
        decode.collected = false;
        decode.output = "";
        const command = root.entry.isImage ? 'cliphist decode "$1" | base64 -w 0' : 'cliphist decode "$1"';
        decode.command = ["bash", "-o", "pipefail", "-c", command, "clipboard-preview", id];
        decode.running = true;
    }

    function finishDecode(): void {
        if (!decode.finished || !decode.collected)
            return;

        const matches = decode.generation === root.generation;
        decode.generation = -1;
        if (!matches) {
            Qt.callLater(root.startDecode);
            return;
        }

        root.loading = false;
        if (decode.succeeded) {
            if (root.entry.isImage) {
                const mime = root.entry.mime === "image/jpg" ? "image/jpeg" : root.entry.mime || "image/png";
                const payload = decode.output.trim();
                if (payload !== "")
                    root.decodedSource = `data:${mime};base64,${payload}`;
            } else {
                const match = decode.output.match(/<img[^>]+src\s*=\s*["']([^"']+)["']/i);
                root.decodedSource = match?.[1] ?? "";
            }
        }
        root.failed = root.decodedSource === "";
    }

    onEntryChanged: {
        generation += 1;
        decodedSource = "";
        failed = false;
        loading = entry?.isImage === true || entry?.needsDecodeForUrl === true;
        Qt.callLater(root.startDecode);
    }

    Process {
        id: decode

        property int generation: -1
        property bool finished: false
        property bool collected: false
        property bool succeeded: false
        property string output: ""

        stdout: StdioCollector {
            onStreamFinished: {
                decode.output = text;
                decode.collected = true;
                root.finishDecode();
            }
        }

        onExited: (exitCode, exitStatus) => { // qmllint disable signal-handler-parameters
            decode.succeeded = exitCode === 0 && exitStatus === 0;
            decode.finished = true;
            root.finishDecode();
        }
    }
}
