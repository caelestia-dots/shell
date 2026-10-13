pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    readonly property int focusSecs: 25 * 60
    readonly property int breakSecs: 5 * 60

    property bool focus: true
    property bool running: false
    property int secondsLeft: focusSecs
    property int sessionsToday: 0
    property string taskId: ""

    readonly property string taskText: Todos.items.find(i => i.id === taskId)?.text ?? ""
    readonly property bool active: running || secondsLeft !== (focus ? focusSecs : breakSecs)

    readonly property string label: `${String(Math.floor(secondsLeft / 60)).padStart(2, "0")}:${String(secondsLeft % 60).padStart(2, "0")}`

    // Wall-clock end time, so the countdown doesn't drift if a tick is delayed
    property double endsAt: 0

    property bool loaded: false

    function save(): void {
        if (loaded)
            saveTimer.restart();
    }

    onFocusChanged: save()
    onRunningChanged: save()
    onTaskIdChanged: save()
    onSessionsTodayChanged: save()
    onSecondsLeftChanged: {
        if (!running)
            save();
    }

    function toggle(): void {
        if (running) {
            running = false;
        } else {
            endsAt = Date.now() + secondsLeft * 1000;
            running = true;
        }
    }

    function toggleTask(id: string): void {
        taskId = taskId === id ? "" : id;
    }

    function reset(): void {
        running = false;
        secondsLeft = focus ? focusSecs : breakSecs;
    }

    function skip(): void {
        focus = !focus;
        reset();
    }

    Timer {
        id: saveTimer

        interval: 500
        onTriggered: file.setText(JSON.stringify({
            focus: root.focus,
            running: root.running,
            endsAt: root.endsAt,
            secondsLeft: root.secondsLeft,
            sessionsToday: root.sessionsToday,
            day: new Date().toDateString(),
            taskId: root.taskId
        }))
    }

    FileView {
        id: file

        printErrors: false
        path: `${Paths.data}/pomodoro.json`
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.focus = d.focus !== false;
                root.taskId = String(d.taskId ?? "");
                if (d.day === new Date().toDateString())
                    root.sessionsToday = Number(d.sessionsToday ?? 0);
                const left = d.running ? Math.round((d.endsAt - Date.now()) / 1000) : Number(d.secondsLeft);
                // a phase that ended while the shell was down restarts fresh, paused
                if (left > 0) {
                    root.secondsLeft = left;
                    if (d.running) {
                        root.endsAt = d.endsAt;
                        root.running = true;
                    }
                } else {
                    root.secondsLeft = root.focus ? root.focusSecs : root.breakSecs;
                }
            } catch (e) {
                console.warn("pomodoro.json unreadable, using defaults");
            }
            root.loaded = true;
        }
        onLoadFailed: root.loaded = true
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.running
        onTriggered: {
            root.secondsLeft = Math.max(0, Math.round((root.endsAt - Date.now()) / 1000));
            if (root.secondsLeft > 0)
                return;

            const task = root.taskText;
            if (root.focus) {
                root.sessionsToday++;
                if (task)
                    Todos.addPomodoro(root.taskId);
            }
            Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "normal", "-i", "timer", root.focus ? "Focus session done" : "Break over", root.focus ? (task ? `Finished: ${task}` : "Take a 5 minute break.") : (task ? `Back to: ${task}` : "Time to focus.")]);
            root.skip();
        }
    }
}
