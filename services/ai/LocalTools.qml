import Quickshell
import QtQuick
import Quickshell.Services.UPower
import qs.services
import qs.modules.launcher.services

// Tools the model can call that run inside the shell. Each entry: description, params (JSON-schema properties), required, run(args) -> string.
QtObject {
    id: root

    function pct(v: var): real {
        return Math.max(0, Math.min(100, Number(v))) / 100;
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
                    return `Added event "${a.summary}"`;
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
            "read_clipboard": {
                description: "Read the user's clipboard text",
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
