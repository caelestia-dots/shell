# Coco roadmap

Coco is the mascot in `modules/dashboard/dash/Mascot.qml`, drawn for a 64x64 box with absolute-px shapes. To use it at another size, put it in a 64px box and scale it.

## Already done
- Draggable on the desktop, position remembered
- Click opens the floating AI chat (`FloatingChat.qml`)
- Avatar in the AI chat header and in each message
- Linked to the Pomodoro timer; Pomodoro state survives shell restarts (`pomodoro.json`)
- Reactions: sleepy at night (23:00-06:00), worried on low battery or high CPU, cheers when a focus session ends
- Speech bubbles for Pomodoro phases, reminders, low battery, high CPU, late night
- Low battery also sends a critical notification and plays the "oops" sound
- Idle behaviour: blinking, sideways glances, looking at the pointer on hover, occasional walks

## Next features (best first)
1. **Do not disturb.** Stay quiet and don't wander during a focus session, fullscreen apps and `GameMode`. Walking already pauses during focus, but not for the other two.
2. **Quick-ask.** A small input beside Coco that sends to the `Ai` service and shows the reply in a bubble. Double-click is taken by the Pomodoro toggle, so use middle-click or a right-click menu item.
3. **Task and calendar reminders.** Coco announces a task due soon (`Todos`) or an event (`GCalendar`) instead of a plain notification.
4. **Habit nudges.** Evening reminder for unfinished habits (`Habits`).
5. **More state reactions.** Excited when music starts, celebrates when all todos are done, reacts when Wi-Fi or VPN drops (`Nmcli`, `VPN`) or a download finishes.
6. **Pomodoro streaks.** Celebrate every fourth session; show today's count in the pill (`sessionsToday` is already saved).
7. **Click to finish a task.** Clicking Coco while a task is linked marks it done.

## Skip
Anything that needs a new background service (screen-watching, voice). The cost is high and the payoff is low.

## Suggested start
Do 1 first (fixes annoying behaviour), then 2 and 3 (most useful).

## Notes for next session
- Work on branch `developer`. `main` mirrors upstream.
- Five commits are not pushed yet: `e5816dc5`, `2bd82387`, `b894d7e7`, `0a7a97b6`, `19525aa7`.
- Shell reloads about 7 seconds after a QML edit. A reload right after a model selection can drop the saved `ai.model` config write.
