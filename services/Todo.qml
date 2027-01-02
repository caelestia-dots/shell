pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

Singleton {
    id: root

    property var activeScreen: null
    property alias tasks: store.tasks

    function toggle(): void {
        const screen = ShellState.forActive()?.modelData;
        if (!screen)
            return;
        if (root.activeScreen === screen)
            root.close();
        else
            root.openOn(screen);
    }

    function openOn(screen): void {
        const components = ShellState.componentsFor(screen);
        // Follow the standard dashboard policy in fullscreen.
        if (!components?.rootWindow || components.rootWindow.hasFullscreen)
            return;
        const state = ShellState.forScreen(screen);
        if (!state)
            return;
        state.dashboard = false;
        state.launcher = false;
        state.session = false;
        activeScreen = screen;
    }

    function close(): void {
        activeScreen = null;
    }

    FileView {
        id: file
        path: Quickshell.dataPath("todo-board.json")
        onAdapterUpdated: saveTimer.restart()
        onSaveFailed: function (error) {
            console.error("TodoBoard: save failed", error);
        }
        JsonAdapter {
            id: store
            property var tasks: []
        }
    }

    Timer {
        id: saveTimer
        interval: 240
        onTriggered: file.writeAdapter()
    }

    IpcHandler {
        target: "todo"
        function toggle(): void {
            root.toggle();
        }
        function open(): void {
            const screen = ShellState.forActive()?.modelData;
            if (screen)
                root.openOn(screen);
        }
        function close(): void {
            root.close();
        }
        function isOpen(): bool {
            return root.activeScreen !== null;
        }
    }
}
