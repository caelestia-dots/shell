import Quickshell
import QtQuick
import Quickshell.Services.UPower
import Quickshell.Bluetooth
import qs.services
import qs.modules.launcher.services

// Tools the model can call that run inside the shell. Each entry: description, params (JSON-schema properties), required, run(args) -> string.
QtObject {
    id: root

    function num(v: var, what: string): real {
        const n = Number(v);
        if (v === null || v === undefined || v === "" || !isFinite(n))
            throw new Error(`${what} must be a number`);
        return n;
    }

    function pct(v: var): real {
        return Math.max(0, Math.min(100, num(v, "percent"))) / 100;
    }

    readonly property var defs: ({
            "add_todo": {
                description: "Add a task to the user's todo list",
                params: {
                    text: {type: "string", description: "Task text"},
                    due_date: {type: "string", description: "Optional due date, YYYY-MM-DD"},
                    due_time: {type: "string", description: "Optional due time, HH:MM (needs due_date)"},
                    priority: {type: "string", description: "none, low, medium or high"}
                },
                required: ["text"],
                run: a => {
                    Todos.add(a.text, a.due_date ?? "", a.due_time ?? "", a.priority ?? "none");
                    return "Added todo: " + a.text;
                }
            },
            "list_todos": {
                description: "List the user's todo items",
                run: () => Todos.items.map(i => `${i.done ? "[x]" : "[ ]"} ${i.text}${i.dueDate ? " (due " + i.dueDate + " " + i.dueTime + ")" : ""}`).join("\n") || "No todos"
            },
            "get_upcoming_events": {
                description: "List the user's upcoming calendar events",
                run: () => GCalendar.upcoming.map(e => `${GCalendar.formatEventTime(e)} ${e.summary}`).join("\n") || "No upcoming events"
            },
            "set_volume": {
                description: "Set the system output volume",
                params: {percent: {type: "number", description: "0-100"}},
                required: ["percent"],
                run: a => {
                    Audio.setVolume(root.pct(a.percent));
                    return `Volume set to ${Math.round(root.pct(a.percent) * 100)}%`;
                }
            },
            "set_brightness": {
                description: "Set the screen brightness",
                params: {percent: {type: "number", description: "0-100"}},
                required: ["percent"],
                run: a => {
                    const m = Brightness.getMonitor("active");
                    if (!m)
                        return "No monitor found";
                    m.setBrightness(root.pct(a.percent));
                    return `Brightness set to ${Math.round(root.pct(a.percent) * 100)}%`;
                }
            },
            "set_wifi": {
                description: "Turn Wi-Fi on or off",
                confirm: true,
                params: {enabled: {type: "boolean", description: "true to turn on"}},
                required: ["enabled"],
                run: a => {
                    Nmcli.enableWifi(!!a.enabled, null);
                    return "Wi-Fi " + (a.enabled ? "on" : "off");
                }
            },
            "open_app": {
                description: "Launch an installed application by name",
                confirm: true,
                params: {name: {type: "string", description: "App name, e.g. Firefox"}},
                required: ["name"],
                run: a => {
                    const app = Apps.search(a.name)?.[0];
                    if (!app)
                        return "No app found matching " + a.name;
                    Apps.launch(app);
                    return "Launched " + app.name;
                }
            },
            "add_event": {
                description: "Add an event to the user's Google Calendar. Use the user's local timezone offset in start and end.",
                confirm: true,
                params: {
                    summary: {type: "string", description: "Event title"},
                    start: {type: "string", description: "Start, RFC3339 with offset, e.g. 2026-06-17T09:00:00+05:30"},
                    end: {type: "string", description: "End, RFC3339 with offset"},
                    location: {type: "string", description: "Optional location"}
                },
                required: ["summary", "start", "end"],
                run: a => {
                    GCalendar.insert(a.summary, a.start, a.end, a.location ?? "");
                    return `Adding event "${a.summary}" (the user is notified if it fails)`;
                }
            },
            "get_system_status": {
                description: "Get the focused window, battery and network state of the user's computer",
                run: () => {
                    const t = Hypr.activeToplevel;
                    const b = UPower.displayDevice;
                    return [`Focused window: ${t ? `${t.title} (${t.lastIpcObject?.class ?? "?"})` : "none"}`, b.isLaptopBattery ? `Battery: ${Math.round(b.percentage * 100)}%${UPower.onBattery ? " (discharging)" : " (charging)"}` : "Battery: none (desktop)", `Network: ${Nmcli.isConnected ? "connected" : "offline"}`].join("\n");
                }
            },
            "get_agent_sessions": {
                description: "List the user's running coding-agent sessions (Claude, Codex, ...): project, state, current tool and recently edited files",
                run: () => {
                    const s = AgentSessions.sessions;
                    return s.length ? s.map(x => `${x.agent} in ${x.project}: ${x.state}${x.tool ? `, ${x.tool}${x.detail ? ` ${x.detail}` : ""}` : ""}${x.subagents > 0 ? `, ${x.subagents} subagents` : ""}${x.edits?.length ? `; edited ${x.edits.slice(0, 3).map(e => e.file).join(", ")}` : ""}`).join("\n") : "No agent sessions running";
                }
            },
            "set_scheme": {
                description: "Change the desktop colour scheme: light or dark mode, a named scheme, or a random one. Give at least one option.",
                confirm: true,
                params: {
                    mode: {type: "string", description: "dark or light"},
                    name: {type: "string", description: "caelestia, everblush, onedark, rosepine, everforest, catppuccin, darkgreen, shadotheme, dracula, solarized, tokyonight, oldworld, gruvbox, nord or dynamic"},
                    random: {type: "boolean", description: "true to pick a random scheme"}
                },
                run: a => {
                    const names = ["caelestia", "everblush", "onedark", "rosepine", "everforest", "catppuccin", "darkgreen", "shadotheme", "dracula", "solarized", "tokyonight", "oldworld", "gruvbox", "nord", "dynamic"];
                    const argv = ["caelestia", "scheme", "set"];
                    if (a.random)
                        argv.push("-r");
                    if (a.name) {
                        if (!names.includes(a.name))
                            return "Unknown scheme " + a.name;
                        argv.push("-n", a.name);
                    }
                    if (a.mode) {
                        if (a.mode !== "dark" && a.mode !== "light")
                            return "Mode must be dark or light";
                        argv.push("-m", a.mode);
                    }
                    if (argv.length === 3)
                        return "Give a mode, a scheme name or random";
                    Quickshell.execDetached(argv);
                    return "Scheme changed";
                }
            },
            "set_wallpaper": {
                description: "Change the wallpaper to an image file, or to a random one from the wallpapers folder",
                confirm: true,
                params: {
                    path: {type: "string", description: "Absolute path of an image file (omit for random)"},
                    random: {type: "boolean", description: "true for a random wallpaper"}
                },
                run: a => {
                    if (a.path) {
                        if (!a.path.startsWith("/"))
                            return "Give an absolute path";
                        Quickshell.execDetached(["caelestia", "wallpaper", "-f", a.path]);
                        return "Wallpaper set to " + a.path;
                    }
                    if (!a.random)
                        return "Give a path or random: true";
                    Quickshell.execDetached(["caelestia", "wallpaper", "-r"]);
                    return "Random wallpaper set";
                }
            },
            "media_control": {
                description: "Control the music/video player: play, pause, next or previous",
                params: {action: {type: "string", description: "play, pause, next or previous"}},
                required: ["action"],
                run: a => {
                    const p = Players.active;
                    if (!p)
                        return "No media player is running";
                    if (a.action === "play")
                        p.play();
                    else if (a.action === "pause")
                        p.pause();
                    else if (a.action === "next")
                        p.next();
                    else if (a.action === "previous")
                        p.previous();
                    else
                        return "Unknown action " + a.action;
                    return `${a.action} on ${p.trackTitle || Players.getIdentity(p)}`;
                }
            },
            "lock_screen": {
                description: "Lock the screen",
                confirm: true,
                run: () => {
                    Quickshell.execDetached(["qs", "-c", "caelestia", "ipc", "call", "lock", "lock"]);
                    return "Screen locked";
                }
            },
            "toggle_dnd": {
                description: "Turn Do Not Disturb (silence notifications) on or off",
                params: {enabled: {type: "boolean", description: "true to silence notifications"}},
                required: ["enabled"],
                run: a => {
                    Notifs.dnd = !!a.enabled;
                    return "Do Not Disturb " + (a.enabled ? "on" : "off");
                }
            },
            "toggle_bluetooth": {
                description: "Turn Bluetooth on or off",
                confirm: true,
                params: {enabled: {type: "boolean", description: "true to turn on"}},
                required: ["enabled"],
                run: a => {
                    const ad = Bluetooth.defaultAdapter; // qmllint disable unresolved-type
                    if (!ad)
                        return "No Bluetooth adapter";
                    ad.enabled = !!a.enabled;
                    return "Bluetooth " + (a.enabled ? "on" : "off");
                }
            },
            "set_timer": {
                description: "Notify the user after a number of minutes (a quick reminder timer)",
                params: {minutes: {type: "number", description: "Minutes from now"}, label: {type: "string", description: "What the timer is for"}},
                required: ["minutes"],
                run: a => {
                    const m = Math.min(1440, Math.max(0.1, root.num(a.minutes, "minutes")));
                    Quickshell.execDetached(["sh", "-c", "sleep \"$1\"; notify-send -u critical Timer \"$2\"", "_", String(Math.round(m * 60)), a.label || "Time is up"]);
                    return `Timer set for ${m} minutes`;
                }
            },
            "take_note": {
                description: "Save a quick note to ~/Documents/coco-notes.md",
                params: {text: {type: "string", description: "Note text"}},
                required: ["text"],
                run: a => {
                    Quickshell.execDetached(["sh", "-c", "mkdir -p ~/Documents && printf '%s  %s\\n' \"$(date '+%F %R')\" \"$1\" >> ~/Documents/coco-notes.md", "_", a.text]);
                    return "Note saved";
                }
            },
            "remember": {
                description: "Remember a lasting fact about the user (name, preferences, projects) for future chats. Use when the user asks you to remember something.",
                confirm: true,
                params: {fact: {type: "string", description: "The fact, as a short sentence"}},
                required: ["fact"],
                run: a => Ai.remember(a.fact)
            },
            "search_files": {
                description: "Find files by name (default) or by text inside them. Returns up to 50 paths. Searches the home folder unless a path is given.",
                confirm: true,
                params: {
                    query: {type: "string", description: "Name pattern (regex) or, with in_content, the text to find"},
                    path: {type: "string", description: "Optional folder to search"},
                    in_content: {type: "boolean", description: "true to search file contents instead of names"}
                },
                required: ["query"],
                argv: a => {
                    const dir = a.path || Quickshell.env("HOME");
                    return a.in_content ? ["rg", "-il", "--max-filesize", "1M", "--", a.query, dir] : ["fd", "-i", "--", a.query, dir];
                }
            },
            "read_clipboard": {
                description: "Read the user's clipboard text",
                confirm: true,
                run: () => Quickshell.clipboardText || "Clipboard is empty"
            },
            "notify": {
                description: "Show a desktop notification to the user",
                params: {title: {type: "string", description: "Title"}, body: {type: "string", description: "Body"}},
                required: ["title"],
                run: a => {
                    Quickshell.execDetached(["notify-send", a.title, a.body ?? ""]);
                    return "Notification sent";
                }
            },
            "pomodoro": {
                description: "Control the Pomodoro focus timer",
                params: {action: {type: "string", description: "start, pause, reset or skip"}},
                required: ["action"],
                run: a => {
                    if (a.action === "start" && !Pomodoro.running || a.action === "pause" && Pomodoro.running)
                        Pomodoro.toggle();
                    else if (a.action === "reset")
                        Pomodoro.reset();
                    else if (a.action === "skip")
                        Pomodoro.skip();
                    else if (a.action !== "start" && a.action !== "pause")
                        return "Unknown action " + a.action;
                    return `Pomodoro ${Pomodoro.running ? "running" : "stopped"}, ${Pomodoro.label} left`;
                }
            }
        })

    function schema(d: var): var {
        return {
            type: "object",
            properties: d.params ?? {},
            required: d.required ?? []
        };
    }

    function geminiDecls(): var {
        return Object.keys(defs).map(n => {
            const d = {name: n, description: defs[n].description};
            if (defs[n].params)
                d.parameters = schema(defs[n]);
            return d;
        });
    }

    function openaiFns(): var {
        return Object.keys(defs).map(n => ({
                    type: "function",
                    function: {
                        name: n,
                        description: defs[n].description,
                        parameters: defs[n].params ? schema(defs[n]) : {}
                    }
                }));
    }

    function call(name: string, args: var): string {
        try {
            return String(defs[name].run(args ?? {}));
        } catch (e) {
            return "Error: " + e;
        }
    }
}
