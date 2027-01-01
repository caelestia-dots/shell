pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.services

// Captures each window into a small downsampled QQuickItemGrabResult through
// a one-at-a-time queue (visible workspace first), clearing captureSource
// after each grab to free the native-resolution DMA-BUF.
Item {
    id: root

    required property ShellScreen screen
    property string pool
    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)

    // Capture queue: at most _maxGrabs captures in flight (each holds a native
    // DMA-BUF until its grab lands), visible workspace first. Every refresh()
    // goes through enqueue(), including retries, so nothing bypasses the cap.
    property var _queue: []
    property int _activeGrabs: 0
    readonly property int _maxGrabs: 1

    function refreshAll(): void {
        for (let i = 0; i < repeater.count; i++)
            repeater.itemAt(i)?.refresh(); // qmllint disable missing-property
    }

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

    function enqueue(cell): void {
        if (!cell || cell.queued || cell.inflight || cell.closing)
            return;
        cell.queued = true;
        _queue.push(cell);
        pump();
    }

    function dequeue(cell): void {
        const idx = _queue.indexOf(cell);
        if (idx >= 0)
            _queue.splice(idx, 1);
        cell.queued = false;
    }

    function releaseSlot(cell): void {
        if (!cell.inflight)
            return;
        cell.inflight = false;
        _activeGrabs = Math.max(0, _activeGrabs - 1);
        pump();
    }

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

    Timer {
        id: settle

        interval: 350
        onTriggered: {
            if (MissionControlState.cardExitDepth > 0) {
                settle.restart();
                return;
            }
            Hyprland.refreshToplevels();
            late.restart();
        }
    }

    Timer {
        id: late

        interval: 250
        onTriggered: {
            if (MissionControlState.cardExitDepth > 0) {
                late.restart();
                return;
            }
            root.refreshAll();
        }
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
            property string key
            property bool closing
            property bool grabbing
            property var grab: null // must stay referenced or grab.url dies
            readonly property url grabUrl: grab ? grab.url : ""
            readonly property bool hasContent: grab !== null
            // Sole reader of lastIpcObject.size: 0x0 until the real size exists,
            // so thumbSize and sized can never disagree (stale 1x1 grab)
            readonly property size thumbSize: {
                const s = modelData?.lastIpcObject.size;
                return s?.[0] > 0 && s?.[1] > 0 ? Qt.size(Math.max(1, Math.round(s[0] * 0.25)), Math.max(1, Math.round(s[1] * 0.25))) : Qt.size(0, 0);
            }
            // Size the capture view and grabToImage from the actual buffer dimensions
            // (view.sourceSize), falling back to thumbSize — avoids baking transparent
            // letterbox bars when lastIpcObject.size lags behind Hyprland's layout.
            readonly property size grabSize: {
                const s = view.sourceSize;
                return s && s.width > 0 && s.height > 0 ? Qt.size(Math.max(1, Math.round(s.width * 0.25)), Math.max(1, Math.round(s.height * 0.25))) : thumbSize;
            }
            readonly property string normAddress: String(modelData?.address ?? "").replace(/^0x/, "").toLowerCase()
            // Null while this window is being closed
            readonly property var target: (closing || WorkspaceCloser.releasing.includes(String(modelData?.address))) ? null : (modelData?.wayland ?? null)

            // Only a new size needs a fresh capture
            readonly property string shape: String(modelData?.lastIpcObject.size ?? "")
            property string lastShape

            // Bounded capture retries, for cells first refreshed before the
            // window is ready to capture (no target or size yet)
            property int tries: 0
            // A new window has no lastIpcObject.size yet: thumbSize would fall
            // back to 1x1 and a 1x1 grab would be stored as success. Never
            // capture until the real size exists.
            readonly property bool sized: thumbSize.width > 0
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
                shapeSettle.stop();
                root.dequeue(cell);
                view.captureSource = null;
                grab = null;
                root.releaseSlot(cell);
                MissionControlState.removeCapture(key, cell);
            }

            width: grabSize.width
            height: grabSize.height

            onShapeChanged: {
                if (!shape || closing)
                    return;
                if (lastShape && shape !== lastShape)
                    shapeSettle.restart();
                lastShape = shape;
            }

            Component.onCompleted: {
                key = `${root.pool}/${root.screen.name}/${modelData.address}`;
                MissionControlState.setCapture(key, cell);
                refresh();
            }
            Component.onDestruction: {
                shapeSettle.stop();
                root.dequeue(cell);
                view.captureSource = null;
                grab = null;
                root.releaseSlot(cell);
                MissionControlState.removeCapture(key, cell);
            }

            onReadyChanged: if (ready)
                refresh()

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
                    Qt.callLater(() => {
                        if (!view || cell.closing || !view.hasContent) {
                            cell.grabbing = false;
                            if (view)
                                view.captureSource = null;
                            root.releaseSlot(cell);
                            return;
                        }
                        const sz = cell.grabSize;
                        if (sz.width <= 0 || sz.height <= 0) {
                            cell.grabbing = false;
                            view.captureSource = null;
                            root.releaseSlot(cell);
                            return;
                        }
                        const ok = view.grabToImage(result => {
                            if (!cell.closing)
                                cell.grab = result;
                            view.captureSource = null;
                            cell.grabbing = false;
                            root.releaseSlot(cell);
                            if (cell.again) {
                                cell.again = false;
                                Qt.callLater(() => cell.refresh());
                            }
                        }, sz);
                        if (!ok) {
                            cell.grabbing = false;
                            view.captureSource = null;
                            root.releaseSlot(cell);
                        }
                    });
                }
            }

            // Lets the window finish moving/retiling before taking a fresh snapshot
            Timer {
                id: shapeSettle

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
