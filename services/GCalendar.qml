pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.utils

Singleton {
    id: root

    readonly property bool enabled: GlobalConfig.services.calendar.enabled

    property list<var> events: []
    readonly property var eventDateSet: {
        const s = new Set();
        for (const ev of events)
            s.add(ev.dateKey);
        return s;
    }
    readonly property list<var> upcoming: {
        const now = Date.now();
        const cutoff = now + GlobalConfig.services.calendar.upcomingHours * 3600000;
        return events.filter(ev => {
            const t = ev.startTime;
            return t >= now && t < cutoff;
        });
    }

    property var notifiedSet: new Set()
    property bool lastFetchFailed: false

    function reportFetchFailure(message: string): void {
        console.warn(lc, message);
        if (!lastFetchFailed) {
            lastFetchFailed = true;
            Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "normal", "-i", "calendar", "Calendar", `Could not refresh events: ${message}`]);
        }
    }

    function hasEvent(date: date): bool {
        if (!enabled)
            return false;
        const y = date.getUTCFullYear();
        const m = String(date.getUTCMonth() + 1).padStart(2, "0");
        const d = String(date.getUTCDate()).padStart(2, "0");
        return eventDateSet.has(`${y}-${m}-${d}`);
    }

    function formatTime(isoStr: string): string {
        if (!isoStr || isoStr.length === 10)
            return Tr.tr("All day");
        const d = new Date(isoStr);
        return Units.twelveHourClock ? Qt.formatDateTime(d, "h:mm AP") : Qt.formatDateTime(d, "hh:mm");
    }

    function formatEventTime(ev: var): string {
        let parts = [];
        if (GlobalConfig.services.calendar.upcomingHours > 24) {
            const d = new Date(ev.start);
            const target = ev.isAllDay ? new Date(ev.start + "T00:00:00") : d;
            const now = new Date();
            const tomorrow = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1);
            const dayAfter = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 2);
            if (target >= now && target < tomorrow)
                parts.push(Tr.tr("Today"));
            else if (target >= tomorrow && target < dayAfter)
                parts.push(Tr.tr("Tomorrow"));
            else
                parts.push(Qt.formatDateTime(target, "ddd, MMM d"));
        }
        parts.push(formatTime(ev.start));
        return parts.join(" · ");
    }

    function parseEvents(data: var): list<var> {
        const parsed = [];
        for (const ev of data) {
            const startStr = ev.start ?? "";
            const isAllDay = startStr.length === 10;
            // Date-only strings parse as UTC midnight per spec; use local midnight instead
            // so all-day events don't drop out of `upcoming` early in UTC+ timezones.
            const startDate = isAllDay ? new Date(startStr + "T00:00:00") : new Date(startStr);
            let dateKey;
            if (isAllDay) {
                dateKey = startStr;
            } else {
                const y = startDate.getFullYear();
                const m = String(startDate.getMonth() + 1).padStart(2, "0");
                const d = String(startDate.getDate()).padStart(2, "0");
                dateKey = `${y}-${m}-${d}`;
            }
            parsed.push({
                summary: ev.summary ?? "",
                start: startStr,
                end: ev.end ?? "",
                location: ev.location ?? "",
                calendar: ev.calendar ?? "",
                startTime: startDate.getTime(),
                dateKey: dateKey,
                isAllDay: isAllDay
            });
        }
        parsed.sort((a, b) => a.startTime - b.startTime);
        return parsed;
    }

    function saveCache(): void {
        cache.setText(JSON.stringify(root.events.map(ev => ({
                        summary: ev.summary,
                        start: ev.start,
                        end: ev.end,
                        location: ev.location,
                        calendar: ev.calendar
                    }))));
    }

    property var insertQueue: []

    // start/end: RFC3339 with offset, e.g. 2026-06-17T09:00:00+05:30
    function insert(summary: string, start: string, end: string, location: string): void {
        insertQueue.push({
            summary,
            command: [GlobalConfig.services.calendar.command, "calendar", "+insert", "--summary", summary, "--start", start, "--end", end].concat(location ? ["--location", location] : [])
        });
        if (!insertProc.running)
            nextInsert();
    }

    function nextInsert(): void {
        if (insertQueue.length === 0)
            return;
        insertProc.current = insertQueue.shift();
        insertProc.command = insertProc.current.command;
        insertProc.running = true;
    }

    Process {
        id: insertProc

        property var current: null

        onExited: code => {
            if (code !== 0)
                Quickshell.execDetached(["notify-send", "Calendar", `Could not add "${current?.summary}"`]);
            root.fetch();
            root.nextInsert();
        }
    }

    function fetch(): void {
        if (!enabled)
            return;
        fetchProc.running = true;
    }

    onEnabledChanged: fetch()

    // Load cached events on startup
    FileView {
        id: cache

        path: `${Paths.state}/gcalendar.json`
        onLoaded: {
            try {
                const data = JSON.parse(text());
                if (root.events.length === 0)
                    root.events = root.parseEvents(data);
            } catch (e) {
                // Ignore corrupt cache
            }
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound)
                setText("[]");
        }
    }

    Process {
        id: fetchProc

        command: [GlobalConfig.services.calendar.command, "calendar", "+agenda", "--days", String(GlobalConfig.services.calendar.agendaDays), "--format", "json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const json = JSON.parse(text);
                    if (json.error) {
                        root.reportFetchFailure(`gws returned an error, keeping cached events: ${json.error.message ?? json.error}`);
                        return;
                    }
                    root.events = root.parseEvents(json.events ?? []);
                    root.saveCache();
                    root.lastFetchFailed = false;
                } catch (e) {
                    root.reportFetchFailure(`failed to parse gws output: ${e}`);
                }
            }
        }
    }

    // Check for reminders
    Timer {
        interval: 30000
        running: root.enabled && GlobalConfig.services.calendar.reminderMinutes > 0
        repeat: true
        onTriggered: {
            const now = Date.now();
            const reminderMs = GlobalConfig.services.calendar.reminderMinutes * 60000;
            for (const ev of root.events) {
                if (ev.isAllDay)
                    continue;
                const diff = ev.startTime - now;
                if (diff > 0 && diff <= reminderMs + 60000 && diff > reminderMs - 60000) {
                    const key = ev.summary + ev.start;
                    if (!root.notifiedSet.has(key)) {
                        root.notifiedSet.add(key);
                        const timeStr = root.formatTime(ev.start);
                        const when = Tr.tr("Starts at %1").arg(timeStr) + (ev.location ? ` - ${ev.location}` : "");
                        if (!Bit.announce(`${ev.summary}: ${when}`, `I have "${ev.summary}" coming up (${when}). Help me prepare.`))
                            Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "normal", "-i", "calendar", ev.summary, when]);
                    }
                }
            }
        }
    }

    // Periodic refresh
    Timer {
        interval: GlobalConfig.services.calendar.refreshInterval * 1000
        running: root.enabled
        repeat: true
        onTriggered: root.fetch()
    }

    // Initial fetch (refreshes cache in background)
    Component.onCompleted: fetch()

    LoggingCategory {
        id: lc

        name: "caelestia.qml.services.gcalendar"
        defaultLogLevel: LoggingCategory.Info
    }
}
