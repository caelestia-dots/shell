pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Caelestia.Config
import qs.services

// Tracks a SUPER + LMB window move. Hyprland binds call start/stop/cancel.
Singleton {
    id: root

    property bool active
    property string address
    property real x
    property real y
    property real startX // cursor position when the window was picked up
    property real startY
    property string originWs
    property real winWidth
    property real winHeight
    property bool wasFloating
    property var openedState: null // ScreenState whose panel this drag opened

    property string dropAddress
    property string dropWs
    property string dropOriginWs

    signal moved
    signal finished(cancelled: bool)

    function start(): void {
        if (!GlobalConfig.missionControl.enabled || (!GlobalConfig.missionControl.onDrag && !MissionControlState.isOpen))
            return;
        address = "";
        originWs = "";
        winWidth = 0;
        winHeight = 0;
        wasFloating = false;
        openedState = null;
        active = true;
        timeout.restart();
        finderSock.connected = true;
    }

    function finish(cancelled: bool): void {
        if (!active)
            return;
        active = false;
        timeout.stop();
        finished(cancelled || !address);
        if (openedState)
            openedState.missionControl = false;
        openedState = null;
    }

    // Delayed so Hyprland has finished its own drop first
    function drop(ws: string, originWs: string): void {
        dropAddress = address;
        dropWs = ws;
        dropOriginWs = originWs;
        dropTimer.restart();
    }

    Timer {
        id: dropTimer

        interval: 60
        onTriggered: MissionDrag.moveWindow(root.dropAddress, root.dropWs, GlobalConfig.missionControl.followWindow, root.dropOriginWs)
    }

    Timer {
        id: timeout

        interval: 15000
        onTriggered: root.finish(true)
    }

    Timer {
        interval: 8
        repeat: true
        running: root.active && root.address !== ""
        onTriggered: cursor.connected = true
    }

    // Ask over Hyprland's request socket for instant pickup (no sh/hyprctl spawn lag)
    Socket {
        id: finderSock

        path: Hyprland.requestSocketPath
        onConnectedChanged: {
            if (connected) {
                write("j/cursorpos");
                flush();
            }
        }

        parser: SplitParser {
            splitMarker: ""
            onRead: data => {
                finderSock.connected = false;
                if (!root.active)
                    return;
                const p = JSON.parse(data);
                const w = Hypr.activeToplevel?.lastIpcObject;
                const m = 12; // border tolerance
                if (!w?.address || !w.at || !w.size || p.x < w.at[0] - m || p.y < w.at[1] - m || p.x > w.at[0] + w.size[0] + m || p.y > w.at[1] + w.size[1] + m) {
                    root.finish(true);
                    return;
                }
                root.x = root.startX = p.x;
                root.y = root.startY = p.y;
                root.originWs = String(w.workspace?.id ?? "");
                root.winWidth = w.size[0];
                root.winHeight = w.size[1];
                root.wasFloating = !!w.floating;
                root.address = String(w.address).replace(/^0x/, "");
                root.moved();
            }
        }
    }

    // Ask over Hyprland's request socket, one connection per reply, rather than spawning hyprctl
    Socket {
        id: cursor

        path: Hyprland.requestSocketPath
        onConnectedChanged: {
            if (connected) {
                write("j/cursorpos");
                flush();
            }
        }

        parser: SplitParser {
            splitMarker: ""
            onRead: data => {
                cursor.connected = false;
                if (!root.active)
                    return;
                const p = JSON.parse(data);
                root.x = p.x;
                root.y = p.y;
                root.moved();
            }
        }
    }

    IpcHandler {
        function start(): void {
            root.start();
        }

        function stop(): void {
            root.finish(false);
        }

        function cancel(): void {
            root.finish(true);
        }

        target: "windowDrag"
    }
}
