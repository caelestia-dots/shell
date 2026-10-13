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
- Quiet mode (`Bit.quiet`): no chatter or wandering during a focus session, fullscreen apps or `GameMode`
- Quick-ask: right-click Coco, type a question, the answer shows in the bubble (`QuickAsk.qml`)
- Task and calendar reminders are spoken by Coco (`Bit.announce`), falling back to a notification when quiet or Coco is off
- Habit nudge after 19:00 for unfinished habits
- Reactions: music starts, all todos done, network or VPN drops, download notification finished
- Pomodoro: today's count in the pill, streak message every fourth session
- Click Coco while a task is linked to mark it done (otherwise opens the chat; the bubble also opens it)
- Chat: slash commands with autocomplete, `/stop` and stop button, `/persona`, hover copy/regenerate, code-block copy, last chat restored after restart, clipboard chips, tool approval (Allow/Deny), token count in header
- Coco offers help on due tasks, calendar events and long notifications (tap the bubble); long quick-ask answers say "Tap to read the rest"

## Skip
Anything that needs a new background service (screen-watching, voice). The cost is high and the payoff is low.

## Notes for next session
- Work on branch `developer`. `main` mirrors upstream.
- Five commits are not pushed yet: `e5816dc5`, `2bd82387`, `b894d7e7`, `0a7a97b6`, `19525aa7`.
- Shell reloads about 7 seconds after a QML edit. A reload right after a model selection can drop the saved `ai.model` config write.
