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
        for (let i = 0; i < repeater.count; i++)
            repeater.itemAt(i)?.refresh();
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
        model: ScriptModel {
            values: Hypr.toplevels.values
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
            readonly property bool ready: !!modelData && !!target && thumbSize.width >= 1 && thumbSize.height >= 1
            // A refresh requested mid-grab is replayed once the grab finishes,
            // instead of being dropped (stale/blank frame after a fast retile)
            property bool again: false

            function refresh(): void {
                console.log("[MCcapture]", modelData?.lastIpcObject?.title ?? "", `${thumbSize.width}x${thumbSize.height}`, `grabbing=${grabbing}`, `hasContent=${view.hasContent}`, `grab=${!!grab}`);
                if (!ready || closing)
                    return;
                if (grabbing) {
                    again = true;
                    return;
                }
                view.captureSource = null;
                view.captureSource = target;
            }

            function release(): void {
                if (closing)
                    return;
                closing = true;
                grabbing = false;
                settle.stop();
                view.live = false;
                view.captureSource = null;
                grab = null;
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
                view.live = false;
                view.captureSource = null;
                grab = null;
                MissionControlState.removeCapture(key, cell);
            }

            onReadyChanged: if (ready) refresh()

            Connections {
                function onIsOpenChanged(): void {
                    if (MissionControlState.isOpen) {
                        cell.tries = 0;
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
                    const ok = grabToImage(result => {
                        if (!cell.closing)
                            cell.grab = result;
                        view.captureSource = null;
                        cell.grabbing = false;
                        if (cell.again) {
                            cell.again = false;
                            Qt.callLater(() => cell.refresh());
                        }
                    }, cell.thumbSize);
                    if (!ok) {
                        cell.grabbing = false;
                        view.captureSource = null;
                    }
                }
            }

            // Lets the window finish moving/retiling before taking a fresh snapshot
            Timer {
                id: settle

                interval: 100
                onTriggered: cell.refresh()
            }

            // Re-attempt the capture until one lands (also un-sticks a grab
            // whose callback never fired and left grabbing=true)
            Timer {
                interval: 400
                repeat: true
                running: cell.ready && (!cell.grab || cell.again) && cell.tries < 10
                onTriggered: {
                    cell.tries++;
                    cell.grabbing = false;
                    cell.refresh();
                }
            }
        }
    }
}
