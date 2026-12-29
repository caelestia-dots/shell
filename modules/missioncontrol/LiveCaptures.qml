pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.services

// Captures each window once into a small downsampled QQuickItemGrabResult, then
// immediately clears captureSource to free the native-resolution DMA-BUF.
Item {
    id: root

    required property ShellScreen screen
    property string pool
    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)

    opacity: 0

    Component.onCompleted: Hyprland.refreshToplevels()

    // thumbSize/shape derive from lastIpcObject, which is stale or missing for a
    // just-spawned window; refresh the toplevel list when one opens.
    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (event.name === "openwindow")
                Hyprland.refreshToplevels();
        }

        target: Hyprland
    }

    // While MC is open, window open/close/move/float/fullscreen events mean
    // captures may have been taken before the window redrew or retiled;
    // re-capture everything once things settle (350 ms + 250 ms later).
    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (["openwindow", "closewindow", "movewindow", "changefloatingmode", "fullscreen"].includes(event.name))
                settle.restart();
        }

        enabled: MissionControlState.isOpen
        target: Hyprland
    }

    function refreshAll(): void {
        console.log("[MCcapture] refreshAll count=", repeater.count);
        for (let i = 0; i < repeater.count; i++)
            repeater.itemAt(i)?.refresh();
    }

    // Capture queue: at most _maxGrabs captures in flight (each holds a native
    // DMA-BUF until its grab lands), visible workspace first. Every refresh()
    // goes through enqueue(), including retries, so nothing bypasses the cap.
    property var _queue: []
    property int _activeGrabs: 0
    readonly property int _maxGrabs: 1

    function _isActiveWs(wsAddr: string): bool {
        const active = root.monitor?.activeWorkspace;
        return !!active && wsAddr !== "" && wsAddr === String(active.address ?? "");
    }

    function pump(): void {
        while (_activeGrabs < _maxGrabs && _queue.length > 0) {
            let idx = _queue.findIndex(c => c && !c.closing && _isActiveWs(String(c.modelData?.workspace?.address ?? "")));
            if (idx < 0)
                idx = 0;
            const cell = _queue.splice(idx, 1)[0];
            cell.queued = false;
            if (!cell || cell.closing || !cell.ready)
                continue;
            cell.inflight = true;
            cell.inflightAt = Date.now();
            _activeGrabs++;
            cell.startCapture();
        }
    }

    function enqueue(cell: Item): void {
        if (!cell || cell.queued || cell.inflight || cell.closing)
            return;
        cell.queued = true;
        _queue.push(cell);
        pump();
    }

    function dequeue(cell: Item): void {
        const idx = _queue.indexOf(cell);
        if (idx >= 0)
            _queue.splice(idx, 1);
        cell.queued = false;
    }

    function releaseSlot(cell: Item): void {
        if (!cell.inflight)
            return;
        cell.inflight = false;
        _activeGrabs = Math.max(0, _activeGrabs - 1);
        pump();
    }

    Timer {
        id: settle

        interval: 350
        onTriggered: {
            Hyprland.refreshToplevels();
            late.restart();
        }
    }

    Timer {
        id: late

        interval: 250
        onTriggered: root.refreshAll()
    }

    Repeater {
        id: repeater
        // One LiveCaptures per screen: only capture windows whose workspace is
        // on this screen's monitor (captureFor falls back across screens for
        // cross-monitor drag clones, so nothing is lost by filtering here).
        model: ScriptModel {
            values: Hypr.toplevels.values.filter(t => {
                const wsMon = t?.workspace?.monitor;
                return !wsMon || !root.monitor || wsMon.name === root.monitor.name;
            })
        }

        Item {
            id: cell

            required property HyprlandToplevel modelData
            readonly property alias view: view
            property string key
            property bool closing
            property bool grabbing
            property var grab: null // must stay referenced or grab.url dies
            readonly property url grabUrl: grab ? grab.url : ""
            readonly property bool hasContent: grab !== null
            readonly property size thumbSize: Qt.size(
                Math.max(1, Math.round((modelData?.lastIpcObject.size?.[0] ?? 4) * 0.25)),
                Math.max(1, Math.round((modelData?.lastIpcObject.size?.[1] ?? 4) * 0.25))
            )
            readonly property string normAddress: String(modelData?.address ?? "").replace(/^0x/, "").toLowerCase()
            // Null while this window is being closed
            readonly property var target: (closing || WorkspaceCloser.releasing.includes(String(modelData?.address))) ? null : (modelData?.wayland ?? null)

            // Only a new size needs a fresh capture
            readonly property string shape: String(modelData?.lastIpcObject.size ?? "")
            property string lastShape

            // Retries: a window spawned while MC is open may have no wayland
            // target / ipc object yet when this cell is created, so the first
            // refresh() can silently no-op and leave a placeholder thumb.
            property int tries: 0
            // A new window has no lastIpcObject.size yet: thumbSize would fall
            // back to 1x1 and a 1x1 grab would be stored as success. Never
            // capture until the real size exists.
            readonly property bool sized: (modelData?.lastIpcObject.size?.[0] ?? 0) > 0
                && (modelData?.lastIpcObject.size?.[1] ?? 0) > 0
            readonly property bool ready: !!target && sized
            property int sizeTries: 0
            // A refresh requested mid-grab is replayed once the grab finishes,
            // instead of being dropped (stale/blank frame after a fast retile)
            property bool again: false
            property bool queued: false // waiting for a capture slot
            property bool inflight: false // holding a capture slot
            property int inflightAt: 0
            property int grabAt: 0

            // All capture requests go through the root queue (cap: one at a
            // time, visible workspace first); retries included.
            function refresh(): void {
                console.log("[MCcapture]", modelData?.lastIpcObject?.title ?? "", `${thumbSize.width}x${thumbSize.height}`, `grabbing=${grabbing}`, `hasContent=${view.hasContent}`, `grab=${!!grab}`);
                if (!ready || closing)
                    return;
                if (grabbing || inflight) {
                    again = true;
                    return;
                }
                root.enqueue(cell);
            }

            function startCapture(): void {
                if (closing || !ready)
                    return;
                view.captureSource = null;
                view.captureSource = target;
            }

            function release(): void {
                if (closing)
                    return;
                closing = true;
                grabbing = false;
                settle.stop();
                root.dequeue(cell);
                view.live = false;
                view.captureSource = null;
                grab = null;
                root.releaseSlot(cell);
                MissionControlState.removeCapture(key, cell);
            }

            width: thumbSize.width
            height: thumbSize.height

            onShapeChanged: {
                if (!shape || closing)
                    return;
                if (lastShape && shape !== lastShape)
                    settle.restart();
                lastShape = shape;
            }

            Component.onCompleted: {
                key = `${root.pool}/${root.screen.name}/${modelData.address}`;
                MissionControlState.setCapture(key, cell);
                refresh();
            }
            Component.onDestruction: {
                settle.stop();
                root.dequeue(cell);
                view.live = false;
                view.captureSource = null;
                grab = null;
                root.releaseSlot(cell);
                MissionControlState.removeCapture(key, cell);
            }

            onReadyChanged: if (ready) refresh()

            Connections {
                function onIsOpenChanged(): void {
                    if (MissionControlState.isOpen) {
                        cell.tries = 0;
                        cell.sizeTries = 0;
                        Hyprland.refreshToplevels();
                        cell.refresh();
                    }
                }

                target: MissionControlState
            }

            Connections {
                function onRawEvent(event: HyprlandEvent): void {
                    if (event.name !== "closewindow")
                        return;
                    const closedAddr = String(event.data ?? "").trim().replace(/^0x/, "").toLowerCase();
                    if (closedAddr && closedAddr === cell.normAddress)
                        cell.release();
                }

                target: Hyprland
            }

            ScreencopyView {
                id: view

                anchors.fill: parent
                live: false

                onHasContentChanged: {
                    if (!hasContent || cell.closing || cell.grabbing)
                        return;
                    cell.grabbing = true;
                    cell.grabAt = Date.now();
                    const ok = grabToImage(result => {
                        if (!cell.closing)
                            cell.grab = result;
                        view.captureSource = null;
                        cell.grabbing = false;
                        root.releaseSlot(cell);
                        if (cell.again) {
                            cell.again = false;
                            Qt.callLater(() => cell.refresh());
                        }
                    }, cell.thumbSize);
                    if (!ok) {
                        cell.grabbing = false;
                        view.captureSource = null;
                        root.releaseSlot(cell);
                    }
                }
            }

            // Lets the window finish moving/retiling before taking a fresh snapshot
            Timer {
                id: settle

                interval: 100
                onTriggered: cell.refresh()
            }

            // Poll for the real size on just-spawned windows
            Timer {
                interval: 200
                repeat: true
                running: !!cell.target && !cell.sized && cell.sizeTries < 10
                onTriggered: {
                    cell.sizeTries++;
                    Hyprland.refreshToplevels();
                }
            }

            // Re-attempt the capture until one lands (also un-sticks a grab
            // whose callback never fired and left grabbing=true holding the
            // queue slot); refresh() re-enters through the queue
            Timer {
                interval: 400
                repeat: true
                running: cell.ready && (!cell.grab || cell.again || cell.inflight) && cell.tries < 10
                onTriggered: {
                    const now = Date.now();
                    const stuckGrab = cell.grabbing && now - cell.grabAt > 1600;
                    const stuckInflight = cell.inflight && !cell.grabbing && now - cell.inflightAt > 1600;
                    if (stuckGrab || stuckInflight) {
                        cell.tries++;
                        cell.grabbing = false;
                        view.captureSource = null;
                        root.releaseSlot(cell);
                        cell.refresh();
                    } else if (!cell.inflight && !cell.queued) {
                        cell.tries++;
                        cell.refresh();
                    }
                }
            }
        }
    }
}
