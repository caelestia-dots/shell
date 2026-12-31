#include "icalparser.hpp"

#include <qhash.h>
#include <qhashfunctions.h>
#include <qregularexpression.h>
#include <qset.h>
#include <qtimezone.h>

#include <algorithm>
#include <functional>
#include <optional>

namespace caelestia::shell::services::agenda {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr int kMaxRecurrenceIterations = 2000;

struct ICalProperty {
    QString name;
    QHash<QString, QString> params;
    QString value;
};

struct ParsedDate {
    QDateTime dt;
    bool isDate = false;
    bool valid = false;
};

struct RRule {
    QString freq;
    int interval = 1;
    int count = -1;
    QDateTime until;
    bool untilIsDate = false;
    QList<QPair<int, int>> byDay; // dayOfWeek (1..7), ordinal (0 if none)
    QList<int> byMonthDay;
    QList<int> byMonth;
    int weekStart = 1;
};

struct RawEvent {
    QString uid;
    QString summary;
    QString description;
    QString location;
    QString url;
    QString status;
    QDateTime start;
    QDateTime end;
    bool allDay = false;
    bool cancelled = false;
    QString rruleText;
    QSet<qint64> exdates;
    bool hasRecurrenceId = false;
    qint64 recurrenceIdEpoch = 0;
};

QList<QString> unfoldLines(const QString& text) {
    QString normalized = text;
    normalized.replace(u"\r\n"_s, u"\n"_s);
    normalized.replace(u'\r', u'\n');

    const auto rawLines = normalized.split(u'\n');
    QList<QString> lines;
    lines.reserve(rawLines.size());
    for (const auto& line : rawLines) {
        if (!line.isEmpty() && (line.at(0) == u' ' || line.at(0) == u'\t') && !lines.isEmpty()) {
            lines.last() += line.mid(1);
        } else if (!line.isEmpty()) {
            lines.append(line);
        }
    }
    return lines;
}

QStringList splitOutsideQuotes(const QString& text, QChar separator) {
    QStringList parts;
    QString current;
    bool inQuotes = false;
    for (const QChar c : text) {
        if (c == u'"') {
            inQuotes = !inQuotes;
            current += c;
        } else if (c == separator && !inQuotes) {
            parts.append(current);
            current.clear();
        } else {
            current += c;
        }
    }
    parts.append(current);
    return parts;
}

std::optional<ICalProperty> parsePropertyLine(const QString& line) {
    int colon = -1;
    bool inQuotes = false;
    for (int i = 0; i < line.size(); ++i) {
        const QChar c = line.at(i);
        if (c == u'"') {
            inQuotes = !inQuotes;
        } else if (c == u':' && !inQuotes) {
            colon = i;
            break;
        }
    }
    if (colon <= 0)
        return std::nullopt;

    const QString head = line.left(colon);
    const QString value = line.mid(colon + 1);
    const auto parts = splitOutsideQuotes(head, u';');
    if (parts.isEmpty())
        return std::nullopt;

    ICalProperty prop;
    prop.name = parts.first().trimmed().toUpper();
    prop.value = value;
    for (qsizetype i = 1; i < parts.size(); ++i) {
        const QString& part = parts.at(i);
        const qsizetype eq = part.indexOf(u'=');
        if (eq <= 0)
            continue;
        const QString key = part.left(eq).trimmed().toUpper();
        QString val = part.mid(eq + 1).trimmed();
        if (val.size() >= 2 && val.startsWith(u'"') && val.endsWith(u'"'))
            val = val.mid(1, val.size() - 2);
        prop.params.insert(key, val);
    }
    return prop;
}

QString unescapeText(const QString& value) {
    QString out;
    out.reserve(value.size());
    for (int i = 0; i < value.size(); ++i) {
        const QChar c = value.at(i);
        if (c == u'\\' && i + 1 < value.size()) {
            const QChar next = value.at(++i);
            if (next == u'n' || next == u'N')
                out += u'\n';
            else
                out += next;
        } else {
            out += c;
        }
    }
    return out;
}

QStringList splitEscapedCommas(const QString& value) {
    QStringList parts;
    QString current;
    for (int i = 0; i < value.size(); ++i) {
        const QChar c = value.at(i);
        if (c == u'\\' && i + 1 < value.size()) {
            current += c;
            current += value.at(++i);
        } else if (c == u',') {
            parts.append(current);
            current.clear();
        } else {
            current += c;
        }
    }
    parts.append(current);
    return parts;
}

ParsedDate parseICalDate(const QString& rawValue, const QHash<QString, QString>& params) {
    QString value = rawValue.trimmed();
    if (value.isEmpty())
        return {};

    const bool explicitDate = params.value(u"VALUE"_s).compare(u"DATE"_s, Qt::CaseInsensitive) == 0;
    bool utc = false;
    if (value.endsWith(u'Z', Qt::CaseInsensitive)) {
        utc = true;
        value.chop(1);
    }

    const bool isDate = explicitDate || (value.size() == 8 && !value.contains(u'T'));
    QTimeZone tz = QTimeZone::systemTimeZone();
    if (!utc && params.contains(u"TZID"_s)) {
        const QByteArray tzid = params.value(u"TZID"_s).toUtf8();
        QTimeZone parsed(tzid);
        if (!parsed.isValid() && tzid.startsWith('/'))
            parsed = QTimeZone(tzid.mid(1));
        if (parsed.isValid())
            tz = parsed;
    }

    if (isDate) {
        if (value.size() < 8)
            return {};
        const QDate date = QDate::fromString(value.left(8), u"yyyyMMdd"_s);
        if (!date.isValid())
            return {};
        return { QDateTime(date, QTime(0, 0), QTimeZone::systemTimeZone()), true, true };
    }

    if (value.size() < 10 || value.at(8) != u'T')
        return {};
    const QDate date = QDate::fromString(value.left(8), u"yyyyMMdd"_s);
    const QString timePart = value.mid(9);
    QTime time;
    if (timePart.size() == 6)
        time = QTime::fromString(timePart, u"HHmmss"_s);
    else if (timePart.size() == 4)
        time = QTime::fromString(timePart, u"HHmm"_s);
    if (!date.isValid() || !time.isValid())
        return {};

    const QDateTime dt(date, time, utc ? QTimeZone::UTC : tz);
    if (!dt.isValid())
        return {};
    return { dt, false, true };
}

qint64 parseDurationMs(const QString& value) {
    static const QRegularExpression re(
        u"^([+-])?P(?:(\\d+)W)?(?:(\\d+)D)?(?:T(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?)?$"_s);
    const auto match = re.match(value.trimmed().toUpper());
    if (!match.hasMatch())
        return -1;

    qint64 ms = 0;
    if (match.captured(2).size() > 0)
        ms += match.captured(2).toLongLong() * 7 * 24 * 3600 * 1000;
    if (match.captured(3).size() > 0)
        ms += match.captured(3).toLongLong() * 24 * 3600 * 1000;
    if (match.captured(4).size() > 0)
        ms += match.captured(4).toLongLong() * 3600 * 1000;
    if (match.captured(5).size() > 0)
        ms += match.captured(5).toLongLong() * 60 * 1000;
    if (match.captured(6).size() > 0)
        ms += match.captured(6).toLongLong() * 1000;
    if (match.captured(1) == u"-"_s)
        ms = -ms;
    return ms;
}

int weekdayFromName(const QString& name) {
    if (name == u"MO"_s)
        return 1;
    if (name == u"TU"_s)
        return 2;
    if (name == u"WE"_s)
        return 3;
    if (name == u"TH"_s)
        return 4;
    if (name == u"FR"_s)
        return 5;
    if (name == u"SA"_s)
        return 6;
    if (name == u"SU"_s)
        return 7;
    return 0;
}

RRule parseRRule(const QString& text) {
    RRule rule;
    const auto parts = text.split(u';', Qt::SkipEmptyParts);
    for (const QString& part : parts) {
        const qsizetype eq = part.indexOf(u'=');
        if (eq <= 0)
            continue;
        const QString key = part.left(eq).trimmed().toUpper();
        const QString value = part.mid(eq + 1).trimmed();

        if (key == u"FREQ"_s) {
            rule.freq = value.toUpper();
        } else if (key == u"INTERVAL"_s) {
            rule.interval = qMax(1, value.toInt());
        } else if (key == u"COUNT"_s) {
            rule.count = value.toInt();
        } else if (key == u"UNTIL"_s) {
            const auto parsed = parseICalDate(value, {});
            if (parsed.valid) {
                rule.until = parsed.isDate ? QDateTime(parsed.dt.date(), QTime(23, 59, 59), QTimeZone::systemTimeZone())
                                           : parsed.dt;
                rule.untilIsDate = parsed.isDate;
            }
        } else if (key == u"BYDAY"_s) {
            for (const QString& token : value.split(u',', Qt::SkipEmptyParts)) {
                const QString upper = token.trimmed().toUpper();
                const QString dayName = upper.right(2);
                const int dow = weekdayFromName(dayName);
                if (dow == 0)
                    continue;
                const QString ordinalText = upper.left(upper.size() - 2);
                int ordinal = 0;
                if (!ordinalText.isEmpty()) {
                    bool ok = false;
                    ordinal = ordinalText.toInt(&ok);
                    if (!ok || qAbs(ordinal) > 53)
                        continue;
                }
                rule.byDay.append({ dow, ordinal });
            }
        } else if (key == u"BYMONTHDAY"_s) {
            for (const QString& token : value.split(u',', Qt::SkipEmptyParts))
                rule.byMonthDay.append(token.toInt());
        } else if (key == u"BYMONTH"_s) {
            for (const QString& token : value.split(u',', Qt::SkipEmptyParts))
                rule.byMonth.append(token.toInt());
        } else if (key == u"WKST"_s) {
            const int dow = weekdayFromName(value.toUpper());
            if (dow > 0)
                rule.weekStart = dow;
        }
    }

    if (rule.freq != u"DAILY"_s && rule.freq != u"WEEKLY"_s && rule.freq != u"MONTHLY"_s && rule.freq != u"YEARLY"_s) {
        rule.freq.clear();
    }
    return rule;
}

bool matchesByMonth(const QDate& date, const QList<int>& months) {
    return months.isEmpty() || months.contains(date.month());
}

bool matchesMonthDay(const QDate& date, const QList<int>& monthDays) {
    if (monthDays.isEmpty())
        return true;
    const int daysInMonth = date.daysInMonth();
    for (const int md : monthDays) {
        const int day = md > 0 ? md : daysInMonth + 1 + md;
        if (date.day() == day)
            return true;
    }
    return false;
}

bool matchesByDayFilter(const QDate& date, const QList<QPair<int, int>>& byDay) {
    if (byDay.isEmpty())
        return true;
    for (const auto& [dow, ordinal] : byDay) {
        Q_UNUSED(ordinal)
        if (date.dayOfWeek() == dow)
            return true;
    }
    return false;
}

QSet<QDate> monthDatesForRule(int year, int month, const RRule& rule, const QDate& dtStartDate) {
    const QDate first(year, month, 1);
    const int daysInMonth = first.daysInMonth();
    QSet<QDate> byMonthDayDates;
    QSet<QDate> byDayDates;

    if (!rule.byMonthDay.isEmpty()) {
        for (const int md : rule.byMonthDay) {
            const int day = md > 0 ? md : daysInMonth + 1 + md;
            if (day >= 1 && day <= daysInMonth)
                byMonthDayDates.insert(QDate(year, month, day));
        }
    }

    if (!rule.byDay.isEmpty()) {
        for (const auto& [dow, ordinal] : rule.byDay) {
            if (ordinal == 0) {
                QDate d = first;
                d = d.addDays((dow - d.dayOfWeek() + 7) % 7);
                while (d.month() == month) {
                    byDayDates.insert(d);
                    d = d.addDays(7);
                }
            } else if (ordinal > 0) {
                QDate d = first;
                d = d.addDays((dow - d.dayOfWeek() + 7) % 7 + 7 * (ordinal - 1));
                if (d.month() == month)
                    byDayDates.insert(d);
            } else {
                QDate d(year, month, daysInMonth);
                d = d.addDays(-((d.dayOfWeek() - dow + 7) % 7) - 7 * (-ordinal - 1));
                if (d.month() == month)
                    byDayDates.insert(d);
            }
        }
    }

    if (!rule.byMonthDay.isEmpty() && !rule.byDay.isEmpty()) {
        QSet<QDate> intersection;
        for (const auto& date : byMonthDayDates) {
            if (byDayDates.contains(date))
                intersection.insert(date);
        }
        return intersection;
    }
    if (!rule.byMonthDay.isEmpty())
        return byMonthDayDates;
    if (!rule.byDay.isEmpty())
        return byDayDates;

    const int day = dtStartDate.day();
    if (day >= 1 && day <= daysInMonth)
        return { QDate(year, month, day) };
    return {};
}

QSet<QDate> yearByDayDates(int year, const RRule& rule) {
    QSet<QDate> dates;
    const QDate first(year, 1, 1);
    const QDate last(year, 12, 31);
    for (const auto& [dow, ordinal] : rule.byDay) {
        if (ordinal == 0) {
            QDate d = first.addDays((dow - first.dayOfWeek() + 7) % 7);
            while (d.year() == year) {
                dates.insert(d);
                d = d.addDays(7);
            }
        } else if (ordinal > 0) {
            QDate d = first.addDays((dow - first.dayOfWeek() + 7) % 7 + 7 * (ordinal - 1));
            if (d.year() == year)
                dates.insert(d);
        } else {
            QDate d = last.addDays(-((last.dayOfWeek() - dow + 7) % 7) - 7 * (-ordinal - 1));
            if (d.year() == year)
                dates.insert(d);
        }
    }
    return dates;
}

void expandRule(const QDateTime& dtStart, const RRule& rule, const QDateTime& rangeStart, const QDateTime& rangeEnd,
    int lookbackDays, const std::function<bool(const QDateTime&)>& onCandidate) {
    if (rule.freq.isEmpty() || !dtStart.isValid())
        return;

    const QDate startDate = dtStart.date();
    const QTime startTime = dtStart.time();
    const QTimeZone tz = dtStart.timeZone();

    int generated = 0;
    int iterations = 0;

    auto process = [&](const QDateTime& candidate) -> bool {
        if (!candidate.isValid())
            return true;
        if (rule.until.isValid()) {
            if (rule.untilIsDate) {
                if (candidate.date() > rule.until.date())
                    return false;
            } else if (candidate.toUTC() > rule.until.toUTC()) {
                return false;
            }
        }
        if (rule.count > 0 && generated >= rule.count)
            return false;
        ++generated;
        return onCandidate(candidate);
    };

    const QDate searchDate =
        rangeStart.isValid() ? rangeStart.toTimeZone(tz).date().addDays(-(qMax(0, lookbackDays) + 2)) : startDate;

    if (rule.freq == u"DAILY"_s) {
        const qint64 stepDays = qMax(1, rule.interval);
        QDate current = startDate;
        if (rule.count < 0 && searchDate > current) {
            const qint64 diff = current.daysTo(searchDate);
            const qint64 jump = diff / stepDays;
            if (jump > 0)
                current = current.addDays(jump * stepDays);
        }
        while (iterations < kMaxRecurrenceIterations) {
            ++iterations;
            if (matchesByMonth(current, rule.byMonth) && matchesMonthDay(current, rule.byMonthDay) &&
                matchesByDayFilter(current, rule.byDay)) {
                if (!process(QDateTime(current, startTime, tz)))
                    break;
            }
            current = current.addDays(stepDays);
        }
        return;
    }

    if (rule.freq == u"WEEKLY"_s) {
        QList<int> weekdays;
        if (rule.byDay.isEmpty()) {
            weekdays.append(startDate.dayOfWeek());
        } else {
            for (const auto& [dow, ordinal] : rule.byDay) {
                Q_UNUSED(ordinal)
                if (!weekdays.contains(dow))
                    weekdays.append(dow);
            }
        }
        std::sort(weekdays.begin(), weekdays.end(), [&](int a, int b) {
            return ((a - rule.weekStart + 7) % 7) < ((b - rule.weekStart + 7) % 7);
        });

        QDate weekStart = startDate.addDays(-((startDate.dayOfWeek() - rule.weekStart + 7) % 7));
        if (rule.count < 0 && searchDate > weekStart) {
            const QDate searchWeekStart = searchDate.addDays(-((searchDate.dayOfWeek() - rule.weekStart + 7) % 7));
            const qint64 diffDays = weekStart.daysTo(searchWeekStart);
            const qint64 step = 7LL * qMax(1, rule.interval);
            const qint64 jump = diffDays / step;
            if (jump > 0)
                weekStart = weekStart.addDays(jump * step);
        }

        const QDate rangeEndDate = rangeEnd.isValid() ? rangeEnd.toTimeZone(tz).date().addDays(7) : QDate();
        const QDate untilDate = rule.until.isValid() ? rule.until.toTimeZone(tz).date() : QDate();
        int safety = 0;
        while (iterations < kMaxRecurrenceIterations && safety < kMaxRecurrenceIterations * 4) {
            ++safety;
            if (rangeEndDate.isValid() && weekStart > rangeEndDate)
                break;
            if (untilDate.isValid() && weekStart > untilDate)
                break;
            bool stop = false;
            for (const int dow : weekdays) {
                if (iterations >= kMaxRecurrenceIterations)
                    break;
                const QDate candidateDate = weekStart.addDays((dow - rule.weekStart + 7) % 7);
                if (candidateDate < startDate)
                    continue;
                if (!matchesByMonth(candidateDate, rule.byMonth) || !matchesMonthDay(candidateDate, rule.byMonthDay))
                    continue;
                ++iterations;
                if (!process(QDateTime(candidateDate, startTime, tz))) {
                    stop = true;
                    break;
                }
            }
            if (stop)
                break;
            weekStart = weekStart.addDays(7 * qMax(1, rule.interval));
        }
        return;
    }

    if (rule.freq == u"MONTHLY"_s) {
        QDate monthStart(startDate.year(), startDate.month(), 1);
        if (rule.count < 0 && searchDate > monthStart) {
            const int diffMonths =
                (searchDate.year() - monthStart.year()) * 12 + (searchDate.month() - monthStart.month());
            const int jump = diffMonths / qMax(1, rule.interval);
            if (jump > 0)
                monthStart = monthStart.addMonths(jump * qMax(1, rule.interval));
        }

        int safety = 0;
        while (iterations < kMaxRecurrenceIterations && safety < kMaxRecurrenceIterations * 4) {
            ++safety;
            if (matchesByMonth(monthStart, rule.byMonth)) {
                auto dates = monthDatesForRule(monthStart.year(), monthStart.month(), rule, startDate);
                QList<QDate> sorted(dates.begin(), dates.end());
                std::sort(sorted.begin(), sorted.end());
                bool stop = false;
                for (const QDate& date : sorted) {
                    if (date < startDate)
                        continue;
                    if (iterations >= kMaxRecurrenceIterations)
                        break;
                    ++iterations;
                    if (!process(QDateTime(date, startTime, tz))) {
                        stop = true;
                        break;
                    }
                }
                if (stop)
                    break;
            }
            monthStart = monthStart.addMonths(qMax(1, rule.interval));
        }
        return;
    }

    if (rule.freq == u"YEARLY"_s) {
        int year = startDate.year();
        if (rule.count < 0 && searchDate.year() > year) {
            const int diff = searchDate.year() - year;
            const int jump = diff / qMax(1, rule.interval);
            if (jump > 0)
                year += jump * qMax(1, rule.interval);
        }

        int safety = 0;
        while (iterations < kMaxRecurrenceIterations && safety < kMaxRecurrenceIterations * 2) {
            ++safety;
            QSet<QDate> dates;
            if (!rule.byMonth.isEmpty()) {
                for (const int month : rule.byMonth) {
                    if (month < 1 || month > 12)
                        continue;
                    dates.unite(monthDatesForRule(year, month, rule, startDate));
                }
            } else if (!rule.byDay.isEmpty()) {
                dates = yearByDayDates(year, rule);
                if (!rule.byMonthDay.isEmpty()) {
                    QSet<QDate> intersection;
                    for (const auto& date : dates) {
                        if (matchesMonthDay(date, rule.byMonthDay))
                            intersection.insert(date);
                    }
                    dates = intersection;
                }
            } else if (!rule.byMonthDay.isEmpty()) {
                for (int month = 1; month <= 12; ++month)
                    dates.unite(monthDatesForRule(year, month, rule, startDate));
            } else {
                dates.insert(QDate(year, startDate.month(), startDate.day()));
            }

            QList<QDate> sorted(dates.begin(), dates.end());
            std::sort(sorted.begin(), sorted.end());
            bool stop = false;
            for (const QDate& date : sorted) {
                if (!date.isValid() || date < startDate)
                    continue;
                if (iterations >= kMaxRecurrenceIterations)
                    break;
                ++iterations;
                if (!process(QDateTime(date, startTime, tz))) {
                    stop = true;
                    break;
                }
            }
            if (stop)
                break;
            year += qMax(1, rule.interval);
        }
    }
}

std::optional<RawEvent> buildRawEvent(const QList<ICalProperty>& props) {
    std::optional<ParsedDate> dtStart;
    std::optional<ParsedDate> dtEnd;
    qint64 durationMs = -1;
    std::optional<ParsedDate> recurrenceId;

    RawEvent raw;
    for (const auto& prop : props) {
        if (prop.name == u"UID"_s) {
            raw.uid = unescapeText(prop.value).trimmed();
        } else if (prop.name == u"SUMMARY"_s) {
            raw.summary = unescapeText(prop.value);
        } else if (prop.name == u"DESCRIPTION"_s) {
            raw.description = unescapeText(prop.value);
        } else if (prop.name == u"LOCATION"_s) {
            raw.location = unescapeText(prop.value);
        } else if (prop.name == u"URL"_s) {
            raw.url = prop.value.trimmed();
        } else if (prop.name == u"STATUS"_s) {
            raw.status = prop.value.trimmed().toUpper();
        } else if (prop.name == u"DTSTART"_s) {
            const auto parsed = parseICalDate(prop.value, prop.params);
            if (parsed.valid)
                dtStart = parsed;
        } else if (prop.name == u"DTEND"_s) {
            const auto parsed = parseICalDate(prop.value, prop.params);
            if (parsed.valid)
                dtEnd = parsed;
        } else if (prop.name == u"DURATION"_s) {
            durationMs = parseDurationMs(prop.value);
        } else if (prop.name == u"RRULE"_s) {
            raw.rruleText = prop.value.trimmed();
        } else if (prop.name == u"EXDATE"_s) {
            for (const QString& token : prop.value.split(u',', Qt::SkipEmptyParts)) {
                const auto parsed = parseICalDate(token, prop.params);
                if (parsed.valid)
                    raw.exdates.insert(parsed.dt.toUTC().toMSecsSinceEpoch());
            }
        } else if (prop.name == u"RECURRENCE-ID"_s) {
            const auto parsed = parseICalDate(prop.value, prop.params);
            if (parsed.valid)
                recurrenceId = parsed;
        }
    }

    if (!dtStart || !dtStart->valid)
        return std::nullopt;

    raw.start = dtStart->dt;
    raw.allDay = dtStart->isDate;
    raw.cancelled = raw.status == u"CANCELLED"_s;

    if (dtEnd && dtEnd->valid) {
        raw.end = dtEnd->dt;
    } else if (durationMs >= 0) {
        if (raw.allDay) {
            const qint64 days = qMax<qint64>(1, (durationMs + 24 * 3600 * 1000 - 1) / (24 * 3600 * 1000));
            raw.end = QDateTime(raw.start.date().addDays(days), QTime(0, 0), QTimeZone::systemTimeZone());
        } else {
            raw.end = raw.start.addMSecs(durationMs);
        }
    } else if (raw.allDay) {
        raw.end = QDateTime(raw.start.date().addDays(1), QTime(0, 0), QTimeZone::systemTimeZone());
    } else {
        raw.end = raw.start;
    }

    if (raw.end < raw.start)
        raw.end = raw.start;

    if (recurrenceId && recurrenceId->valid) {
        raw.hasRecurrenceId = true;
        raw.recurrenceIdEpoch = recurrenceId->dt.toUTC().toMSecsSinceEpoch();
    }

    return raw;
}

QList<AgendaTask> parseVTodosFromProps(const QList<QList<ICalProperty>>& components) {
    QList<AgendaTask> tasks;
    for (const auto& props : components) {
        AgendaTask task;
        std::optional<ParsedDate> due;
        std::optional<ParsedDate> dtStart;
        int priority = 0;
        bool skip = false;

        for (const auto& prop : props) {
            if (prop.name == u"UID"_s) {
                task.remoteId = unescapeText(prop.value).trimmed();
            } else if (prop.name == u"SUMMARY"_s) {
                task.content = unescapeText(prop.value);
            } else if (prop.name == u"DESCRIPTION"_s) {
                task.description = unescapeText(prop.value);
            } else if (prop.name == u"URL"_s) {
                task.url = prop.value.trimmed();
            } else if (prop.name == u"STATUS"_s) {
                const QString status = prop.value.trimmed().toUpper();
                if (status == u"COMPLETED"_s || status == u"CANCELLED"_s)
                    skip = true;
            } else if (prop.name == u"DUE"_s) {
                const auto parsed = parseICalDate(prop.value, prop.params);
                if (parsed.valid)
                    due = parsed;
            } else if (prop.name == u"DTSTART"_s) {
                const auto parsed = parseICalDate(prop.value, prop.params);
                if (parsed.valid)
                    dtStart = parsed;
            } else if (prop.name == u"PRIORITY"_s) {
                priority = prop.value.trimmed().toInt();
            } else if (prop.name == u"CATEGORIES"_s) {
                for (const QString& token : splitEscapedCommas(prop.value)) {
                    const QString category = unescapeText(token).trimmed();
                    if (!category.isEmpty())
                        task.labels.append(category);
                }
            }
        }

        if (skip || (task.content.trimmed().isEmpty() && task.remoteId.isEmpty()))
            continue;

        if (priority >= 1 && priority <= 4)
            task.priority = 4;
        else if (priority == 5)
            task.priority = 3;
        else if (priority >= 6 && priority <= 9)
            task.priority = 2;
        else
            task.priority = 1;

        const auto& dateSource = due ? due : dtStart;
        if (dateSource && dateSource->valid) {
            if (dateSource->isDate) {
                task.dueDate = isoDate(dateSource->dt.date());
            } else {
                const QDateTime local = dateSource->dt.toLocalTime();
                task.dueDate = isoDate(local.date());
                if (local.time() != QTime(0, 0))
                    task.dueTime = local.time().toString(u"HH:mm"_s);
            }
        }

        if (task.remoteId.isEmpty()) {
            const QString basis = task.content + u"|"_s + task.dueDate;
            task.remoteId = u"vtodo-"_s + QString::number(qHash(basis), 16);
        }
        task.id = task.remoteId;
        task.kind = u"caldav"_s;
        tasks.append(task);
    }
    return tasks;
}

} // namespace

QString formatICalUtc(const QDateTime& dateTime) {
    return dateTime.toUTC().toString(u"yyyyMMddTHHmmssZ"_s);
}

QList<AgendaEvent> parseICalEvents(const QString& ics, const QDateTime& rangeStart, const QDateTime& rangeEnd) {
    QList<AgendaEvent> events;
    if (ics.trimmed().isEmpty() || !rangeStart.isValid() || !rangeEnd.isValid() || rangeStart >= rangeEnd)
        return events;

    QList<QList<ICalProperty>> eventComponents;
    QList<QList<ICalProperty>> todoComponents;

    const auto lines = unfoldLines(ics);
    bool inEvent = false;
    bool inTodo = false;
    int nestedDepth = 0;
    QList<ICalProperty> currentProps;

    for (const QString& line : lines) {
        const QString trimmed = line.trimmed();
        const QString upper = trimmed.toUpper();

        if (upper.startsWith(u"BEGIN:"_s)) {
            const QString component = upper.mid(6);
            if (!inEvent && !inTodo && component == u"VEVENT"_s) {
                inEvent = true;
                nestedDepth = 0;
                currentProps.clear();
            } else if (!inEvent && !inTodo && component == u"VTODO"_s) {
                inTodo = true;
                nestedDepth = 0;
                currentProps.clear();
            } else if (inEvent || inTodo) {
                ++nestedDepth;
            }
            continue;
        }

        if (upper.startsWith(u"END:"_s)) {
            const QString component = upper.mid(4);
            if (inEvent && component == u"VEVENT"_s && nestedDepth == 0) {
                eventComponents.append(currentProps);
                inEvent = false;
                currentProps.clear();
            } else if (inTodo && component == u"VTODO"_s && nestedDepth == 0) {
                todoComponents.append(currentProps);
                inTodo = false;
                currentProps.clear();
            } else if ((inEvent || inTodo) && nestedDepth > 0) {
                --nestedDepth;
            }
            continue;
        }

        if ((inEvent || inTodo) && nestedDepth == 0) {
            const auto prop = parsePropertyLine(line);
            if (prop)
                currentProps.append(*prop);
        }
    }
    Q_UNUSED(todoComponents)

    QList<RawEvent> masters;
    QHash<QString, RawEvent> overrides;
    for (const auto& props : eventComponents) {
        const auto raw = buildRawEvent(props);
        if (!raw)
            continue;
        if (raw->hasRecurrenceId) {
            const QString key = raw->uid + u"|"_s + QString::number(raw->recurrenceIdEpoch);
            overrides.insert(key, *raw);
        } else {
            masters.append(*raw);
        }
    }

    auto appendOccurrence = [&](const RawEvent& raw, const QDateTime& occurrenceStart, const QDateTime& occurrenceEnd,
                                const QString& baseId, const QString& suffix, bool recurring) {
        const QDate startDate = occurrenceStart.toLocalTime().date();
        QDate endDate = occurrenceEnd.toLocalTime().date();
        if (raw.allDay) {
            endDate = occurrenceEnd.date().addDays(-1);
            if (endDate < occurrenceStart.date())
                endDate = occurrenceStart.date();
        } else if (occurrenceEnd <= occurrenceStart) {
            endDate = startDate;
        }

        auto makeEvent = [&](const QDate& displayDate) {
            AgendaEvent event;
            event.uid = raw.uid;
            event.id = baseId + suffix;
            if (raw.allDay && displayDate != occurrenceStart.date())
                event.id += u"@"_s + displayDate.toString(u"yyyyMMdd"_s);
            else if (raw.allDay && endDate > occurrenceStart.date())
                event.id += u"@"_s + displayDate.toString(u"yyyyMMdd"_s);
            event.summary = raw.summary;
            event.description = raw.description;
            event.location = raw.location;
            event.url = raw.url;
            event.start = occurrenceStart;
            event.end = occurrenceEnd;
            event.allDay = raw.allDay;
            event.recurring = recurring;
            event.displayDate = displayDate;
            event.endDate = endDate;
            events.append(event);
        };

        if (raw.allDay) {
            const QDate firstDate = occurrenceStart.date();
            const QDate lastDate = endDate;
            for (QDate day = firstDate; day <= lastDate; day = day.addDays(1)) {
                const QDateTime dayStart(day, QTime(0, 0), QTimeZone::systemTimeZone());
                const QDateTime dayEnd(day.addDays(1), QTime(0, 0), QTimeZone::systemTimeZone());
                if (dayEnd <= rangeStart || dayStart >= rangeEnd)
                    continue;
                makeEvent(day);
            }
            return;
        }

        const bool overlaps = occurrenceEnd <= occurrenceStart
                                  ? (occurrenceStart >= rangeStart && occurrenceStart < rangeEnd)
                                  : (occurrenceEnd > rangeStart && occurrenceStart < rangeEnd);
        if (!overlaps)
            return;

        QDate displayDate = startDate;
        const QDate rangeStartDate = rangeStart.toLocalTime().date();
        const QDate rangeEndDateExclusive = rangeEnd.toLocalTime().date();
        if (displayDate < rangeStartDate)
            displayDate = rangeStartDate;
        if (displayDate >= rangeEndDateExclusive)
            displayDate = rangeEndDateExclusive.addDays(-1);
        makeEvent(displayDate);
    };

    for (const RawEvent& master : masters) {
        if (master.cancelled)
            continue;

        const QString uid =
            master.uid.isEmpty()
                ? u"evt-"_s + QString::number(qHash(master.summary + u"|"_s + master.start.toString(Qt::ISODate)), 16)
                : master.uid;

        if (master.rruleText.isEmpty()) {
            appendOccurrence(master, master.start, master.end, uid, {}, false);
            continue;
        }

        const RRule rule = parseRRule(master.rruleText);
        if (rule.freq.isEmpty()) {
            appendOccurrence(master, master.start, master.end, uid, {}, false);
            continue;
        }

        const bool allDay = master.allDay;
        const int allDayDuration =
            allDay ? static_cast<int>(qMax<qsizetype>(1, master.start.date().daysTo(master.end.date()))) : 0;
        const qint64 timedDurationMs = qMax<qint64>(0, master.start.msecsTo(master.end));
        const int lookbackDays =
            allDay ? allDayDuration : static_cast<int>((timedDurationMs + 24 * 3600 * 1000 - 1) / (24 * 3600 * 1000));

        expandRule(master.start, rule, rangeStart, rangeEnd, lookbackDays, [&](const QDateTime& candidate) -> bool {
            if (candidate >= rangeEnd)
                return false;

            const QString overrideKey = master.uid + u"|"_s + QString::number(candidate.toUTC().toMSecsSinceEpoch());
            if (master.exdates.contains(candidate.toUTC().toMSecsSinceEpoch()))
                return true;
            if (!master.uid.isEmpty() && overrides.contains(overrideKey))
                return true;

            QDateTime occurrenceEnd;
            if (allDay) {
                const QDate candidateDate = candidate.date();
                occurrenceEnd =
                    QDateTime(candidateDate.addDays(allDayDuration), QTime(0, 0), QTimeZone::systemTimeZone());
            } else {
                occurrenceEnd = candidate.addMSecs(timedDurationMs);
            }

            appendOccurrence(master, candidate, occurrenceEnd, uid,
                u"#"_s + QString::number(candidate.toUTC().toSecsSinceEpoch()), true);
            return true;
        });
    }

    for (const RawEvent& overrideEvent : std::as_const(overrides)) {
        if (overrideEvent.cancelled)
            continue;
        const QString uid =
            overrideEvent.uid.isEmpty()
                ? u"evt-"_s +
                      QString::number(qHash(overrideEvent.summary + overrideEvent.start.toString(Qt::ISODate)), 16)
                : overrideEvent.uid;
        appendOccurrence(overrideEvent, overrideEvent.start, overrideEvent.end, uid,
            u"#"_s + QString::number(overrideEvent.recurrenceIdEpoch), false);
    }

    std::sort(events.begin(), events.end(), [](const AgendaEvent& a, const AgendaEvent& b) {
        if (a.displayDate != b.displayDate)
            return a.displayDate < b.displayDate;
        if (a.allDay != b.allDay)
            return a.allDay;
        if (a.start != b.start)
            return a.start < b.start;
        return a.summary < b.summary;
    });

    return events;
}

QList<AgendaTask> parseICalTasks(const QString& ics) {
    if (ics.trimmed().isEmpty())
        return {};

    QList<QList<ICalProperty>> todoComponents;
    const auto lines = unfoldLines(ics);
    bool inTodo = false;
    int nestedDepth = 0;
    QList<ICalProperty> currentProps;

    for (const QString& line : lines) {
        const QString upper = line.trimmed().toUpper();
        if (upper.startsWith(u"BEGIN:"_s)) {
            const QString component = upper.mid(6);
            if (!inTodo && component == u"VTODO"_s) {
                inTodo = true;
                nestedDepth = 0;
                currentProps.clear();
            } else if (inTodo) {
                ++nestedDepth;
            }
            continue;
        }
        if (upper.startsWith(u"END:"_s)) {
            const QString component = upper.mid(4);
            if (inTodo && component == u"VTODO"_s && nestedDepth == 0) {
                todoComponents.append(currentProps);
                inTodo = false;
                currentProps.clear();
            } else if (inTodo && nestedDepth > 0) {
                --nestedDepth;
            }
            continue;
        }
        if (inTodo && nestedDepth == 0) {
            const auto prop = parsePropertyLine(line);
            if (prop)
                currentProps.append(*prop);
        }
    }

    return parseVTodosFromProps(todoComponents);
}

QString markVTodoCompleted(const QString& rawIcs, const QDateTime& nowUtc, const QString& uid) {
    if (rawIcs.isEmpty())
        return rawIcs;

    const bool crlf = rawIcs.contains(u"\r\n"_s);
    const QString lineEnding = crlf ? u"\r\n"_s : u"\n"_s;
    QString normalized = rawIcs;
    normalized.replace(u"\r\n"_s, u"\n"_s);
    normalized.replace(u'\r', u'\n');

    QStringList lines = normalized.split(u'\n');
    bool trailingNewline = false;
    if (!lines.isEmpty() && lines.last().isEmpty()) {
        trailingNewline = true;
        lines.removeLast();
    }

    int beginIndex = -1;
    int endIndex = -1;
    for (int i = 0; i < lines.size(); ++i) {
        const QString upper = lines.at(i).trimmed().toUpper();
        if (upper != u"BEGIN:VTODO"_s)
            continue;

        int candidateEnd = -1;
        QString candidateUid;
        for (int j = i + 1; j < lines.size(); ++j) {
            const QString lineUpper = lines.at(j).trimmed().toUpper();
            if (lineUpper == u"END:VTODO"_s) {
                candidateEnd = j;
                break;
            }
            if (candidateUid.isEmpty()) {
                QString line = lines.at(j);
                while (j + 1 < lines.size()) {
                    const QString& next = lines.at(j + 1);
                    if (next.isEmpty() || (next.at(0) != u' ' && next.at(0) != u'\t'))
                        break;
                    line += next.mid(1);
                    ++j;
                }
                const auto prop = parsePropertyLine(line);
                if (prop && prop->name == u"UID"_s)
                    candidateUid = unescapeText(prop->value).trimmed();
            }
        }
        if (candidateEnd < 0)
            break;

        if (uid.isEmpty() || candidateUid == uid) {
            beginIndex = i;
            endIndex = candidateEnd;
            break;
        }
        i = candidateEnd;
    }

    if (beginIndex < 0 || endIndex < 0)
        return rawIcs;

    const QString stamp = formatICalUtc(nowUtc);
    QStringList result;
    result.reserve(lines.size() + 4);
    bool skipFolded = false;
    for (int i = 0; i < lines.size(); ++i) {
        if (i > beginIndex && i < endIndex) {
            const QString& line = lines.at(i);
            const bool continuation = !line.isEmpty() && (line.at(0) == u' ' || line.at(0) == u'\t');
            if (skipFolded) {
                if (continuation)
                    continue;
                skipFolded = false;
            }
            const QString upper = line.trimmed().toUpper();
            if (upper.startsWith(u"STATUS:"_s) || upper.startsWith(u"STATUS;"_s) || upper.startsWith(u"COMPLETED:"_s) ||
                upper.startsWith(u"COMPLETED;"_s) || upper.startsWith(u"PERCENT-COMPLETE:"_s) ||
                upper.startsWith(u"PERCENT-COMPLETE;"_s) || upper.startsWith(u"DTSTAMP:"_s) ||
                upper.startsWith(u"DTSTAMP;"_s)) {
                skipFolded = true;
                continue;
            }
        } else {
            skipFolded = false;
        }
        if (i == endIndex) {
            result.append(u"STATUS:COMPLETED"_s);
            result.append(u"COMPLETED:"_s + stamp);
            result.append(u"PERCENT-COMPLETE:100"_s);
            result.append(u"DTSTAMP:"_s + stamp);
        }
        result.append(lines.at(i));
    }

    QString output = result.join(lineEnding);
    if (trailingNewline)
        output += lineEnding;
    return output;
}

} // namespace caelestia::shell::services::agenda
