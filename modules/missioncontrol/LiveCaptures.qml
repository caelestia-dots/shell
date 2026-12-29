pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.services

// The only place windows are captured. Invisible itself; WindowThumb draws from it
Item {
    id: root

    required property ShellScreen screen
    property string pool

    opacity: 0

    Component.onCompleted: Hyprland.refreshToplevels()

    Repeater {
        model: ScriptModel {
            values: Hypr.toplevels.values
        }

        Item {
            id: cell

            required property HyprlandToplevel modelData
            readonly property alias view: view
            property string key
            property bool retried
            property bool closing
            property bool recapturing
            readonly property string normAddress: String(modelData?.address ?? "").replace(/^0x/, "").toLowerCase()
            // Null while this window is being closed
            readonly property var target: (closing || WorkspaceCloser.releasing.includes(String(modelData?.address))) ? null : (modelData?.wayland ?? null)

            // Only a new size needs a new capture; a move or an empty refresh does not
            readonly property string shape: String(modelData?.lastIpcObject.size ?? "")
            property string lastShape

            function release(): void {
                if (closing)
                    return;
                closing = true;
                recapturing = false;
                settle.stop();
                view.live = false;
                MissionControlState.removeCapture(key, cell);
                Qt.callLater(() => {
                    if (view)
                        view.captureSource = null;
                });
            }

            // Keep registered in MissionControlState so WindowThumb holds its last frame instead of flickering;
            // just stop live streaming before releasing captureSource on the next turn.
            function recapture(): void {
                if (closing || !target)
                    return;
                recapturing = true;
                view.live = false;
                settle.restart();
                Qt.callLater(() => {
                    if (view && (cell.closing || cell.recapturing))
                        view.captureSource = null;
                });
            }

            width: Math.max(1, modelData?.lastIpcObject.size?.[0] ?? 1)
            height: Math.max(1, modelData?.lastIpcObject.size?.[1] ?? 1)

            onShapeChanged: {
                if (!shape || closing)
                    return;
                if (lastShape && shape !== lastShape && (view.hasContent || settle.running))
                    recapture();
                lastShape = shape;
            }

            Component.onCompleted: {
                key = `${root.pool}/${root.screen.name}/${modelData.address}`;
                MissionControlState.setCapture(key, cell);
            }
            Component.onDestruction: {
                settle.stop();
                view.live = false;
                view.captureSource = null;
                MissionControlState.removeCapture(key, cell);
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
                captureSource: cell.target
                live: !cell.closing && !cell.recapturing && !!cell.target

                onHasContentChanged: {
                    if (hasContent)
                        cell.retried = false;
                }
            }

            // Lets the window finish moving/retiling before asking for it again
            Timer {
                id: settle

                interval: 100
                onTriggered: {
                    cell.recapturing = false;
                    if (cell.closing || !cell.target)
                        return;
                    view.captureSource = Qt.binding(() => cell.target);
                    view.live = Qt.binding(() => !cell.closing && !cell.recapturing && !!cell.target);
                }
            }

            // A failed or stopped capture never resumes by itself (e.g. after a resize)
            Timer {
                interval: cell.retried ? 500 : 150 // Quick first retry
                repeat: true
                running: !cell.closing && !cell.recapturing && !view.hasContent && !settle.running && !!cell.target
                onTriggered: {
                    cell.retried = true;
                    cell.recapture();
                }
            }
        }
    }
}
