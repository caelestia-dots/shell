pragma Singleton

import Quickshell
import Caelestia.I18n

Singleton {
    enum Format {
        Compact,      // 1h 2m 3s
        Abbreviated,  // 1 hour, 2 mins, 3 secs
        Full,         // 1 hour, 2 minutes, 3 seconds
        Clock         // 1:02:03
    }

    enum Unit {
        Seconds,
        Minutes,
        Hours,
        Days
    }

    readonly property var _secondsPerUnit: [1, 60, 3600, 86400]

    function format(seconds: real, style: int, minUnit: int, maxUnit: int): string {
        const fields = parts(seconds, style, minUnit, maxUnit);

        switch (style) {
        case Duration.Clock:
            return fields.join(":");
        case Duration.Compact:
            return fields.join(" ");
        case Duration.Abbreviated:
            return fields.join(Tr.trCtx(", ", "duration component separator"));
        case Duration.Full:
            return fields.join(Tr.trCtx(", ", "uptime component separator"));
        default:
            return "";
        }
    }

    function parts(seconds: real, style: int, minUnit: int, maxUnit: int): var {
        if (minUnit < Duration.Seconds || maxUnit > Duration.Days || minUnit > maxUnit)
            return [];

        // The largest unit absorbs all higher units; discard the remainder below minUnit.
        const values = [];
        for (let unit = maxUnit; unit >= minUnit; --unit) {
            const scale = _secondsPerUnit[unit];
            values[unit] = Math.floor(seconds / scale);
            seconds %= scale;
        }

        // Keep the combined translation so translators can reorder the fields.
        if (style === Duration.Compact && minUnit === Duration.Minutes && maxUnit === Duration.Hours) {
            const hours = values[Duration.Hours];
            const minutes = values[Duration.Minutes];
            if (hours > 0)
                // TRANSLATORS: %1 = hours, %2 = minutes
                return [Tr.trCtx("%1h %2m", "battery time remaining").arg(hours).arg(minutes)];

            // TRANSLATORS: %1 = minutes
            return [Tr.trCtx("%1m", "battery time remaining").arg(minutes)];
        }

        const fields = [];
        for (let unit = maxUnit; unit >= minUnit; --unit) {
            const value = values[unit];
            if (style === Duration.Clock) {
                // Always show the last two fields when available, even for 0:00.
                if (value > 0 || fields.length || unit <= minUnit + 1)
                    fields.push(fields.length ? value.toString().padStart(2, "0") : value.toString());
            } else if (style === Duration.Compact) {
                if (value > 0 || unit === minUnit)
                    fields.push(_compactUnit(unit, value));
            } else if (value > 0 || (style === Duration.Full && unit === minUnit && !fields.length)) {
                fields.push(_wordUnit(unit, value, style));
            }
        }
        return fields;
    }

    function _compactUnit(unit: int, value: real): string {
        switch (unit) {
        case Duration.Days:
            return Tr.trCtx("%1d", "duration").arg(value);
        case Duration.Hours:
            return Tr.trCtx("%1h", "duration").arg(value);
        case Duration.Minutes:
            return Tr.trCtx("%1m", "duration").arg(value);
        case Duration.Seconds:
            return Tr.trCtx("%1s", "duration").arg(value);
        default:
            return "";
        }
    }

    function _wordUnit(unit: int, value: int, style: int): string {
        switch (unit) {
        case Duration.Days:
            return Tr.trN("%n day", "%n days", value);
        case Duration.Hours:
            return Tr.trN("%n hour", "%n hours", value);
        case Duration.Minutes:
            return style === Duration.Abbreviated ? Tr.trN("%n min", "%n mins", value) : Tr.trN("%n minute", "%n minutes", value);
        case Duration.Seconds:
            return style === Duration.Abbreviated ? Tr.trN("%n sec", "%n secs", value) : Tr.trN("%n second", "%n seconds", value);
        default:
            return "";
        }
    }
}
