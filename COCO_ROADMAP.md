# Coco roadmap

Coco is the mascot in `modules/dashboard/dash/Mascot.qml`, drawn for a 64x64 box with absolute-px shapes. To use it at another size, put it in a 64px box and scale it. State and settings live in `services/Bit.qml`; the chat brain is `services/Ai.qml`.

## Features Coco has now

### The mascot
- Sits on the desktop (`DesktopBit.qml`); draggable, position remembered (`bit.json`); middle-click or drop it at a screen edge to hop monitors, `caelestia shell bit here`/`next` (or "Bring here" in the dashboard) to pull it to the focused one
- Click opens the floating AI chat (`FloatingChat.qml`); double-click toggles the Pomodoro timer
- Click while a task is linked to the Pomodoro marks it done (otherwise opens the chat; the bubble also opens it)
- Moods mirror coding-agent sessions (working, waiting for approval, error, idle, sleep) and the chat (thinking, waiting for tool approval)
- Seasonal outfits (pumpkin, santa, party) or a chosen one
- Idle behaviour: blinking, sideways glances, looks at the pointer on hover, occasional walks, dances when music plays
- Sounds for done, oops, ask, approve (Allow) and focus mode start/end, all synthesized by `scripts/make-sounds.py` (Coucou's sounds are copyrighted, don't copy them); settings to turn desktop Coco, sounds, walking, talking and reminders on or off
- Coding-agent sessions arrive over a socket (`services/AgentSessions.qml`, relay `scripts/agent-hook.py`); Claude, Codex, Copilot and Muse permission requests and questions pop up as a card at the top of the screen over any app (Allow, Deny, Always, pick an answer) except in focus mode; also answerable from the dashboard or keyboard shortcuts; weekly recap in the dashboard ("Save recap image" writes a 1080x1920 PNG to Pictures); the card shows "+N waiting" when more approvals are queued
- Focus mode (`/focus-mode [on|off]`, `Bit.focusMode`): Coco goes quiet, the agent approval card is held back (still in the dashboard) and Do Not Disturb is turned on; the previous Do Not Disturb state returns when it ends. A running Pomodoro focus phase quiets Coco and holds the card too, without touching Do Not Disturb
- Drop a file on desktop Coco: it attaches the file and opens the chat (only works where Coco is visible on the bare desktop)
- Custom sounds: put `ask.*`, `done.*`, `oops.*`, `approve.*`, `focus-start.*` or `focus-end.*` (wav/mp3/ogg) in `~/.local/share/caelestia/sounds/` to replace the built-in ones
- Body colour: pick theme, alt, accent or soft in the dashboard settings chips (follows the theme palette)
- PR watch (settings chip, off by default): every 5 minutes `gh` checks your open PRs; Coco tells you when CI fails or passes or a review is approved or asks for changes. Needs `gh` logged in; the first poll only records state
- Deploy watch (settings chip, off by default): needs a Vercel key in Services; every 5 minutes Coco checks and tells you when a deployment finishes or fails. The first poll only records state
- Bond: focus sessions (+20 xp), finished agent runs (+5) and clearing all todos (+10) raise Coco's level (shown as "Lv N" on the dashboard card, bar in the wardrobe); levels 2 to 6 unlock the cap, bow, shades, cat ears, flower, headphones, top hat, wizard, halo and crown outfits. Seasonal outfits stay free
- Monday recap offer: the first Monday after the briefing, Coco offers a summary of last week's agent work (skipped when there were no sessions)
- Agents: sessions show a subagent count (needs the SubagentStart/SubagentStop hooks, so re-run `scripts/install-agent-hooks.sh`), and the Agents tab has an "Activity log" of the last 300 events (`agent-log.json`, also `/agents log`)
- Quiet mode (`Bit.quiet`): no chatter or wandering during focus mode, a Pomodoro focus phase, fullscreen apps or `GameMode`

### Reactions and speech bubbles
- Sleepy at night (23:00-06:00), worried on low battery or high CPU (low battery also sends a critical notification and the "oops" sound)
- Cheers when a focus session ends, all todos are done, or a download finishes; comments on music starting
- Tells you when the network or VPN drops (a drop must last 4s)
- Water, eye-rest and stretch reminders; habit nudge after 19:00 for unfinished habits
- Pomodoro phases in the bubble, today's count in the pill, streak message every fourth session; Pomodoro survives restarts (`pomodoro.json`)
- Task and calendar reminders are spoken by Coco (`Bit.announce`), falling back to a notification when quiet or Coco is off
- Proactive help: due tasks, calendar events and notifications with a long body offer help; tap the bubble and Coco starts on it
- Warns when Claude usage is almost full
- Morning briefing offer (first time after 05:00 each day); tap it and Coco summarizes events, tasks, habits and weather
- Messages from chat apps (Telegram, Discord, WhatsApp, Signal, Slack, mail...) offer a drafted reply
- Looks confused (`?` and a lopsided face) when an AI request fails

### Quick-ask (`QuickAsk.qml`)
- Right-click Coco, type a question, the answer shows in the bubble even in quiet mode
- Long answers end with "Tap to read the rest"; the forum button opens the full chat

### AI chat
- Providers and models switchable in the header (Gemini, OpenAI, Mistral, Anthropic, xAI, Ollama, CLI models); Ollama is re-scanned when the chat opens
- Slash commands with a suggestion popup (Tab completes, descriptions wrap), command output shown as a console-style card; `/help` lists them all
- Streaming bubbles, markdown, code blocks with a copy button, thinking dots
- Stop button and `/stop`; hover a reply for copy, regenerate and continue; hover your own message to edit and resend it
- Each reply shows its model and response time on hover; the header shows state (Thinking, Waiting for you), persona and token count
- The last chat is saved and restored after a restart; history panel (clock icon) to load, delete or save chats
- Attach files or images: drop them on the chat, `/region [question]` to drag a box on screen (asks right away when you give a question), `/translate [language]` to translate the text in a box, `/window` for the focused window, `/attach [path]`, `/paste` for the clipboard image, `/screenshot`
- Empty screen has starter prompts and clipboard chips (explain, translate, summarize what you copied)
- Personas (`/persona`): coder, tutor, brief, translator, editor
- Memory: `/remember`, `/memory`, `/forget`; facts live in `coco-memory.json` and go into every chat; the AI can save facts itself
- Voice: mic button (or the voice shortcut) records, transcribes with whisper and sends
- History panel has a search box over all saved chats (also `/search`)
- Cost readout in the header and `/tokens`; built-in prices for the Claude API models, other models need `/price [input] [output]`
- `/briefing` sends today's events, tasks, habits and weather for a summary
- Routines (`/routine`): named lists of commands saved in `coco-routines.json`, run with `/name`; `/focus` ships as a default

### Slash commands
`/clear` `/stop` `/remember` `/memory` `/forget` `/briefing` `/search` `/price` `/retry` `/undo` `/summary` `/model` `/temp` `/tool` `/key` `/prompt` `/system` `/persona` `/tokens` `/copy` `/screenshot` `/region` `/translate` `/window` `/attach` `/paste` `/todo` `/pomodoro` `/focus-mode` `/agents` `/volume` `/brightness` `/open` `/wifi` `/routine` `/save` `/load` `/rename` `/delete` `/chats` `/export` `/help`

### Tools the AI can call (`services/ai/LocalTools.qml`)
- Run without asking: `search_files` (fd by name, rg by content, 50 results), `add_todo`, `list_todos`, `get_upcoming_events`, `set_volume`, `set_brightness`, `read_clipboard`, `notify`, `pomodoro`, `get_system_status`, `get_agent_sessions`, `media_control`, `toggle_dnd`, `set_timer`, `take_note`, `remember`
- Ask for Allow/Deny first: `open_app`, `set_wifi`, `toggle_bluetooth`, `lock_screen`, `set_scheme` (light/dark, named scheme, random), `set_wallpaper`, `add_event` (Google Calendar), `run_shell_command`

## Not done
- Built-in prices only cover the four Claude API models (Gemini, GPT, Mistral, Grok still need `/price`)
- Reply drafts only copy-paste; Coco can't send the reply itself
- `/focus-mode` was typed and timed (12ms, not the freeze everyone blamed it for), but the Do Not Disturb switch still was not watched
- Not clicked through: `/window` in the chat (the grab command was checked by hand), PR watch notices (never saw a real CI change), "Save recap image" (compiles, PNG never written), drop-on-Coco, custom sounds folder, `/agents`
- Interactions added in the last batch (mic, history search, drafts, briefing offer, confused face, `search_files`, built-in prices) were loaded but not clicked through

- Also not clicked through: `/region`, `/translate`, `set_scheme`, `set_wallpaper`, deploy watch (never saw a real deployment change), level-up bubble, Monday recap offer. Subagent counts and the activity log were checked by sending fake events to the agent socket
- The activity log is a list, not a step-by-step replay

## Skip
Anything that needs a new background service (screen-watching, voice). The cost is high and the payoff is low.

## Notes for next session
- Work on branch `developer`. `main` mirrors upstream. Nothing from this work is pushed; check `git log origin/developer..developer`.
- Shell reloads about 7 seconds after a QML edit. A reload right after a model selection can drop the saved `ai.model` config write.
- A new QML file or a new line in `shell.qml` needs `cmake -S . -B build` once, then touch an existing file; `entr` doesn't watch new files and `shell.qml` is read at configure time.
- Verify QML changes by touching a file and checking `qs log` for errors; qmllint is not installed.
- The desktop freezes (input dead, screen alive) are **not** the focus grab fixed in `7f2cfcb5`.
  One hit on 2026-10-19 20:28 running `/clear` in the chat and the heartbeat stopped dead, which
  means the QML event loop was blocked, not that a grab was eating input. `saveChat()` is innocent
  (it writes the file in microseconds, checked against a standalone quickshell instance) and
  `lastSession.json` was never written, so the block is inside `clearMessages()` or one of the
  bindings that re-evaluate synchronously when `messageIDs` is emptied — the chat's empty state
  reads `Quickshell.clipboardText` in exactly such a binding, which is the current suspect. Still
  **not root-caused**; see RECOVERY.md section 3.
- Found while digging: `dropFrom(-1)` looped forever and froze the shell the same way. Fixed in
  `2bff53e5`, checked by `node scripts/test-dropfrom.js`. Separate bug from the `/clear` freeze.
- Left in the working tree for that, uncommitted: `Bit.dbg()` writes grab and window events plus a
  3s heartbeat to `~/coco-debug.log` (`services/Bit.qml`, `FloatingChat.qml`, `QuickAsk.qml`,
  `ContentWindow.qml`), and now brackets `/clear` too — `runCommand`, each step of
  `clearMessages()` and the clipboard read in `AiChat.qml` (`services/Ai.qml`, `AiChat.qml`).
  Heartbeat still writing during a freeze = input grab, heartbeat stopped = the main thread
  blocked, and the last line names the statement. Strip it once the `/clear` freeze is pinned down.
- The log only survives in `$HOME`: the frozen instance's quickshell log under
  `/run/user/1000/quickshell/by-id/` is deleted when it exits and `dev.log` is truncated on restart,
  so neither existed afterwards.
- Drive Coco from the terminal instead of clicking, it is much faster to test:
  `qs -c caelestia ipc call drawers toggle aiChat`, `... ipc call bit next|here|screen`.
