import QtQuick
import Caelestia.Config
import Caelestia.I18n
import "../dashboard/dash"
import qs.components
import qs.services

// Bit sitting on the desktop; drag it anywhere, the spot is remembered.
// The Loader stretches the root to the screen, so Bit lives in an inner item.
Item {
    id: root

    // The desktop clock's rectangle; walks never end on it.
    property rect avoid: Qt.rect(0, 0, 0, 0)

    Item {
        id: spot

        width: 96
        height: 96
        // The drawers window grabs input in a strip along the screen edges (bar + drag-to-open panels), so Coco rests clear of it.
        readonly property real minX: 150
        readonly property real maxX: root.width - width - 90
        readonly property real minY: 90
        readonly property real maxY: root.height - height - 90

        x: Math.max(minX, Math.min(maxX, Bit.deskX >= 0 ? Bit.deskX : maxX))
        y: Math.max(minY, Math.min(maxY, Bit.deskY >= 0 ? Bit.deskY : root.height - height - 260))

        property bool walking: false
        property int walkMs: 1500

        Binding {
            target: Bit
            property: "spotX"
            value: spot.x
        }

        Binding {
            target: Bit
            property: "spotY"
            value: spot.y
        }

        Behavior on x {
            enabled: spot.walking && !mascot.drag.active

            NumberAnimation {
                duration: spot.walkMs
                easing.type: Easing.InOutSine
            }
        }

        Behavior on y {
            enabled: spot.walking && !mascot.drag.active

            NumberAnimation {
                duration: spot.walkMs
                easing.type: Easing.InOutSine
            }
        }

        function walk(): bool {
            const m = 32;
            for (let i = 0; i < 8; i++) {
                const nx = Math.max(minX, Math.min(maxX, x + (Math.random() - 0.5) * 360));
                const ny = Math.max(minY, Math.min(maxY, y + (Math.random() - 0.5) * 160));
                const a = root.avoid;
                if (a.width > 0 && nx + width + m > a.x && nx - m < a.x + a.width && ny + height + m > a.y && ny - m < a.y + a.height)
                    continue;
                walkMs = Math.max(600, Math.hypot(nx - x, ny - y) * 14);
                walking = true;
                Bit.moveDesktop(nx, ny);
                walkDone.interval = walkMs + 50;
                walkDone.restart();
                return true;
            }
            return false;
        }

        // force: user-asked speech, shown even when talking is off or Coco is in quiet mode
        function say(text: string, force: bool): void {
            if (!force && (!Bit.talk || Bit.quiet))
                return;
            Bit.suggestion = "";
            bubble.text = text;
            bubble.shown = true;
            playing.restart();
            bubbleHide.interval = Math.max(3800, text.length * 70);
            bubbleHide.restart();
        }

        function finishTask(): bool {
            const task = Pomodoro.running ? Todos.items.find(i => i.id === Pomodoro.taskId && !i.done) : null;
            if (!task)
                return false;
            Todos.toggle(task.id);
            Pomodoro.taskId = "";
            mascot.cheer();
            say(Tr.tr("Task done: %1").arg(task.text), true);
            return true;
        }

        function pick(list: var): string {
            return list[Math.floor(Math.random() * list.length)];
        }

        Timer {
            id: bubbleHide

            interval: 3800
            onTriggered: {
                bubble.shown = false;
                Bit.suggestion = "";
            }
        }

        Connections {
            property string prev: Bit.mood
            property int prevPending: Bit.pending

            target: Bit

            function onMoodChanged(): void {
                if (Bit.mood === "error")
                    spot.say(Tr.tr("Oops, something broke"));
                else if (Bit.mood === "waiting")
                    spot.say(Tr.tr("Waiting for you"));
                else if (Bit.mood === "idle" && (prev === "working" || prev === "waiting"))
                    spot.say(Tr.tr("All done!"));
                prev = Bit.mood;
            }

            function onPendingChanged(): void {
                if (Bit.pending > prevPending)
                    spot.say(Tr.tr("Needs your OK"));
                prevPending = Bit.pending;
            }

            function onWorriedChanged(): void {
                if (!Bit.worried)
                    return;
                spot.say(Bit.lowBattery ? Tr.tr("Battery is low, find a charger!") : Tr.tr("The CPU is working really hard."));
            }

            function onNightChanged(): void {
                if (Bit.night)
                    spot.say(Tr.tr("It's late... time to rest?"));
            }

            function onTiredChanged(): void {
                if (Bit.tired)
                    spot.say(Tr.tr("Claude usage is almost full"));
            }
        }

        Connections {
            target: Bit

            function onReacted(text: string, cheer: bool): void {
                if (cheer)
                    mascot.cheer();
                spot.say(text);
            }

            function onReplied(text: string): void {
                spot.say(text, true);
            }
        }

        Connections {
            target: Ai

            function onFailed(): void {
                mascot.confuse();
            }
        }

        Connections {
            target: Pomodoro

            function onFocusChanged(): void {
                if (!Pomodoro.running)
                    return;
                const n = Pomodoro.sessionsToday;
                const streak = !Pomodoro.focus && n > 0 && n % 4 === 0;
                if (!Pomodoro.focus)
                    mascot.cheer();
                spot.say(streak ? Tr.tr("%1 sessions today, what a streak! Take a good break.").arg(n) : Pomodoro.focus ? Tr.tr("Focus time!") : Tr.tr("Break time! Stretch a little."));
            }
        }

        Timer {
            interval: 30 * 60 * 1000
            running: Bit.remind
            repeat: true
            onTriggered: {
                if (Bit.quiet || (!Pomodoro.focus && Pomodoro.running))
                    return;
                spot.say(spot.pick([Tr.tr("Drink some water."), Tr.tr("Rest your eyes, look far away."), Tr.tr("Stand up and stretch."), Tr.tr("Sit up straight.")]), true);
            }
        }

        Timer {
            id: clickTimer

            interval: Qt.styleHints.mouseDoubleClickInterval
            onTriggered: {
                if (!spot.finishTask())
                    ShellState.forActive().aiChat = true;
            }
        }

        Timer {
            id: playing

            interval: 2200
        }

        Timer {
            id: walkDone

            onTriggered: spot.walking = false
        }

        Connections {
            target: mascot.drag

            function onActiveChanged(): void {
                if (mascot.drag.active) {
                    walkDone.stop();
                    spot.walking = false;
                } else if (Screens.screens.length > 1 && (spot.x <= 40 || spot.x >= root.width - spot.width - 40)) {
                    Bit.nextScreen(spot.y);
                } else {
                    Bit.moveDesktop(Math.max(spot.minX, Math.min(spot.maxX, spot.x)), Math.max(spot.minY, Math.min(spot.maxY, spot.y)));
                }
            }
        }

        DropArea {
            anchors.fill: parent
            onDropped: drop => {
                if (!drop.hasUrls)
                    return;
                Ai.attachFile(drop.urls[0].toString());
                ShellState.forActive().aiChat = true;
                spot.say(Tr.tr("Got it, what should I do with it?"), true);
            }
        }

        BitMascot {
            id: mascot

            mood: Ai.awaiting ? "waiting" : Ai.busy && (Bit.mood === "sleep" || Bit.mood === "idle") ? "working" : (spot.walking || playing.running) && Bit.mood === "sleep" ? "idle" : Bit.mood
            anchors.fill: parent
            scale: 1.5
            drag.target: spot
            drag.minimumX: 0
            drag.maximumX: root.width - spot.width
            drag.minimumY: 0
            drag.maximumY: root.height - spot.height
            onPrimaryClicked: clickTimer.restart()
            onSecondaryClicked: Bit.askOpen = !Bit.askOpen
            onMiddleClicked: Bit.nextScreen(spot.y)
            onPrimaryDoubleClicked: {
                clickTimer.stop();
                Pomodoro.toggle();
                spot.say(Pomodoro.running ? Tr.tr("Let's focus!") : Tr.tr("Timer paused."));
            }
            transform: Translate {
                id: bob
            }
            rotation: 0

            SequentialAnimation {
                running: spot.walking
                loops: Animation.Infinite
                onRunningChanged: if (!running) {
                    bob.y = 0;
                    mascot.rotation = 0;
                }

                ParallelAnimation {
                    NumberAnimation {
                        target: bob
                        property: "y"
                        to: -5
                        duration: 160
                        easing.type: Easing.OutQuad
                    }

                    NumberAnimation {
                        target: mascot
                        property: "rotation"
                        to: 5
                        duration: 160
                    }
                }

                ParallelAnimation {
                    NumberAnimation {
                        target: bob
                        property: "y"
                        to: 0
                        duration: 160
                        easing.type: Easing.InQuad
                    }

                    NumberAnimation {
                        target: mascot
                        property: "rotation"
                        to: -5
                        duration: 160
                    }
                }
            }
        }

        Timer {
            interval: 6000
            running: true
            repeat: true
            onTriggered: {
                interval = 6000 + Math.random() * 10000;
                if (mascot.drag.active || spot.walking || Bit.quiet || Bit.mood === "working" || Bit.mood === "waiting")
                    return;
                const chat = !bubble.shown && Math.random() < 0.35;
                if (Bit.walk && Math.random() < 0.5 && spot.walk()) {
                    if (chat)
                        spot.say(spot.pick([Tr.tr("Just stretching my legs."), Tr.tr("Off for a stroll.")]));
                    return;
                }
                playing.restart();
                mascot.cheer();
                if (chat)
                    spot.say(spot.pick([Tr.tr("Wheee!"), Tr.tr("Boing!"), Tr.tr("Look at me!")]));
            }
        }

        Item {
            id: bubble

            property string text
            property bool shown: false

            width: label.width + 24
            height: label.implicitHeight + 14
            x: Math.max(8 - spot.x, Math.min(root.width - 8 - spot.x - width, (spot.width - width) / 2))
            y: Math.max(8 - spot.y, -height - 22)
            opacity: shown ? 1 : 0
            scale: shown ? 1 : 0.85
            visible: opacity > 0
            transformOrigin: Item.Bottom

            Behavior on opacity {
                NumberAnimation {
                    duration: 200
                }
            }

            Behavior on scale {
                NumberAnimation {
                    duration: 200
                    easing.type: Easing.OutBack
                }
            }

            Rectangle {
                width: 10
                height: 10
                rotation: 45
                x: spot.width / 2 - bubble.x - 5
                y: bubble.height - 6
                color: bubbleBody.color
            }

            Rectangle {
                id: bubbleBody

                anchors.fill: parent
                radius: 12
                color: Colours.palette.m3surfaceContainerHighest

                TextMetrics {
                    id: metrics

                    text: bubble.text
                    font: label.font
                }

                StyledText {
                    id: label

                    anchors.centerIn: parent
                    width: Math.min(280, Math.ceil(metrics.width) + 2)
                    text: bubble.text
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignHCenter
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.body.builders.small.build()
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        bubble.shown = false;
                        if (Bit.suggestion) {
                            if (!Ai.runCommand(Bit.suggestion))
                                Ai.sendUserMessage(Bit.suggestion);
                            Bit.suggestion = "";
                        }
                        ShellState.forActive().aiChat = true;
                    }
                }
            }
        }

        StyledRect {
            id: pill

            readonly property real below: Math.min(spot.height + 18, root.height - spot.y - height - 8)

            visible: Pomodoro.active
            x: (spot.width - width) / 2
            y: below
            implicitWidth: pillLabel.implicitWidth + 20
            implicitHeight: pillLabel.implicitHeight + 8
            radius: height / 2
            color: Pomodoro.focus ? Colours.palette.m3primaryContainer : Colours.palette.m3tertiaryContainer

            StyledText {
                id: pillLabel

                anchors.centerIn: parent
                text: Pomodoro.sessionsToday > 0 ? `${Pomodoro.label}  ·  ${Pomodoro.sessionsToday}` : Pomodoro.label
                color: Pomodoro.focus ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onTertiaryContainer
                font: Tokens.font.body.builders.small.build()
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    Pomodoro.reset();
                    spot.say(Tr.tr("Timer cleared."));
                }
            }
        }
    }
}
