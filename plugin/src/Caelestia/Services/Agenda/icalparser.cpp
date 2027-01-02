#include "icalparser.hpp"

#include <qhash.h>
#include <qhashfunctions.h>
#include <qregularexpression.h>
#include <qset.h>
#include <qtimezone.h>

#include <algorithm>
#include <functional>
#include <optional>
#include <ranges>
#include <utility>

namespace caelestia::shell::services::agenda {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr int k_maxRecurrenceIterations = 2000;
constexpr qint64 k_msPerDay = qint64{ 24 } * 3600 * 1000;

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
            tz = std::move(parsed);
    }

    if (isDate) {
        if (value.size() < 8)
            return {};
        const QDate date = QDate::fromString(value.left(8), u"yyyyMMdd"_s);
        if (!date.isValid())
            return {};
        return { .dt = QDateTime(date, QTime(0, 0), QTimeZone::systemTimeZone()), .isDate = true, .valid = true };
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
    return { .dt = dt, .isDate = false, .valid = true };
}

qint64 parseDurationMs(const QString& value) {
    static const QRegularExpression k_re(
        u"^([+-])?P(?:(\\d+)W)?(?:(\\d+)D)?(?:T(?:(\\d+)H)?(?:(\\d+)M)?(?:(\\d+)S)?)?$"_s);
    const auto match = k_re.match(value.trimmed().toUpper());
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

void parseRRuleByDay(RRule& rule, const QString& value) {
    const auto tokens = value.split(u',', Qt::SkipEmptyParts);
    for (const auto& token : tokens) {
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
}

void parseRRuleIntList(const QString& value, QList<int>& target) {
    const auto tokens = value.split(u',', Qt::SkipEmptyParts);
    for (const auto& token : tokens)
        target.append(token.toInt());
}

void applyRRuleKey(RRule& rule, const QString& key, const QString& value) {
    if (key == u"FREQ"_s) {
        rule.freq = value.toUpper();
    } else if (key == u"INTERVAL"_s) {
        rule.interval = qMax(1, value.toInt());
    } else if (key == u"COUNT"_s) {
        rule.count = value.toInt();
    } else if (key == u"UNTIL"_s) {
        const auto parsed = parseICalDate(value, {});
        if (parsed.valid) {
            rule.until =
                parsed.isDate ? QDateTime(parsed.dt.date(), QTime(23, 59, 59), QTimeZone::systemTimeZone()) : parsed.dt;
            rule.untilIsDate = parsed.isDate;
        }
    } else if (key == u"BYDAY"_s) {
        parseRRuleByDay(rule, value);
    } else if (key == u"BYMONTHDAY"_s) {
        parseRRuleIntList(value, rule.byMonthDay);
    } else if (key == u"BYMONTH"_s) {
        parseRRuleIntList(value, rule.byMonth);
    } else if (key == u"WKST"_s) {
        const int dow = weekdayFromName(value.toUpper());
        if (dow > 0)
            rule.weekStart = dow;
    }
}

RRule parseRRule(const QString& text) {
    RRule rule;
    const auto parts = text.split(u';', Qt::SkipEmptyParts);
    for (const auto& part : parts) {
        const qsizetype eq = part.indexOf(u'=');
        if (eq <= 0)
            continue;
        applyRRuleKey(rule, part.left(eq).trimmed().toUpper(), part.mid(eq + 1).trimmed());
    }

    const bool supported =
        rule.freq == u"DAILY"_s || rule.freq == u"WEEKLY"_s || rule.freq == u"MONTHLY"_s || rule.freq == u"YEARLY"_s;
    if (!supported)
        rule.freq.clear();
    return rule;
}

bool matchesByMonth(const QDate& date, const QList<int>& months) {
    return months.isEmpty() || months.contains(date.month());
}

int resolveMonthDay(int dayOfMonth, int daysInMonth) {
    return dayOfMonth > 0 ? dayOfMonth : daysInMonth + 1 + dayOfMonth;
}

bool matchesMonthDay(const QDate& date, const QList<int>& monthDays) {
    if (monthDays.isEmpty())
        return true;
    const int daysInMonth = date.daysInMonth();
    return std::ranges::any_of(monthDays, [&](int md) {
        return date.day() == resolveMonthDay(md, daysInMonth);
    });
}

bool matchesByDayFilter(const QDate& date, const QList<QPair<int, int>>& byDay) {
    if (byDay.isEmpty())
        return true;
    return std::ranges::any_of(byDay, [&](const QPair<int, int>& entry) {
        return date.dayOfWeek() == entry.first;
    });
}

QSet<QDate> monthByMonthDayDates(int year, int month, const QList<int>& byMonthDay) {
    const int daysInMonth = QDate(year, month, 1).daysInMonth();
    QSet<QDate> dates;
    for (const int md : byMonthDay) {
        const int day = resolveMonthDay(md, daysInMonth);
        if (day >= 1 && day <= daysInMonth)
            dates.insert(QDate(year, month, day));
    }
    return dates;
}

void addMonthByDayDates(QSet<QDate>& dates, int year, int month, const QList<QPair<int, int>>& byDay) {
    const QDate first(year, month, 1);
    const int daysInMonth = first.daysInMonth();
    for (const auto& [dow, ordinal] : byDay) {
        if (ordinal == 0) {
            QDate d = first;
            d = d.addDays((dow - d.dayOfWeek() + 7) % 7);
            while (d.month() == month) {
                dates.insert(d);
                d = d.addDays(7);
            }
        } else if (ordinal > 0) {
            const QDate d = first.addDays((dow - first.dayOfWeek() + 7) % 7 + 7 * (ordinal - 1));
            if (d.month() == month)
                dates.insert(d);
        } else {
            const QDate lastDay(year, month, daysInMonth);
            const QDate d = lastDay.addDays(-((lastDay.dayOfWeek() - dow + 7) % 7) - 7 * (-ordinal - 1));
            if (d.month() == month)
                dates.insert(d);
        }
    }
}

QSet<QDate> monthDatesForRule(int year, int month, const RRule& rule, const QDate& dtStartDate) {
    if (rule.byMonthDay.isEmpty() && rule.byDay.isEmpty()) {
        const int daysInMonth = QDate(year, month, 1).daysInMonth();
        const int day = dtStartDate.day();
        if (day >= 1 && day <= daysInMonth)
            return { QDate(year, month, day) };
        return {};
    }

    QSet<QDate> byMonthDayDates;
    if (!rule.byMonthDay.isEmpty())
        byMonthDayDates = monthByMonthDayDates(year, month, rule.byMonthDay);

    QSet<QDate> byDayDates;
    if (!rule.byDay.isEmpty())
        addMonthByDayDates(byDayDates, year, month, rule.byDay);

    if (rule.byMonthDay.isEmpty())
        return byDayDates;
    if (rule.byDay.isEmpty())
        return byMonthDayDates;

    QSet<QDate> intersection;
    for (const auto& date : std::as_const(byMonthDayDates)) {
        if (byDayDates.contains(date))
            intersection.insert(date);
    }
    return intersection;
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
            const QDate d = first.addDays((dow - first.dayOfWeek() + 7) % 7 + 7 * (ordinal - 1));
            if (d.year() == year)
                dates.insert(d);
        } else {
            const QDate d = last.addDays(-((last.dayOfWeek() - dow + 7) % 7) - 7 * (-ordinal - 1));
            if (d.year() == year)
                dates.insert(d);
        }
    }
    return dates;
}

bool exceedsRuleUntil(const QDateTime& candidate, const RRule& rule) {
    if (!rule.until.isValid())
        return false;
    if (rule.untilIsDate)
        return candidate.date() > rule.until.date();
    return candidate.toUTC() > rule.until.toUTC();
}

struct RecurrenceExpander {
    const RRule& rule;
    const std::function<bool(const QDateTime&)>& onCandidate;
    QDate startDate;
    QTime startTime;
    QTimeZone tz;
    int generated = 0;
    int iterations = 0;

    bool process(const QDateTime& candidate) {
        if (!candidate.isValid())
            return true;
        if (exceedsRuleUntil(candidate, rule))
            return false;
        if (rule.count > 0 && generated >= rule.count)
            return false;
        ++generated;
        return onCandidate(candidate);
    }

    void expandDaily(const QDate& searchDate) {
        const qint64 stepDays = qMax(1, rule.interval);
        QDate current = startDate;
        if (rule.count < 0 && searchDate > current) {
            const qint64 diff = current.daysTo(searchDate);
            const qint64 jump = diff / stepDays;
            if (jump > 0)
                current = current.addDays(jump * stepDays);
        }
        while (iterations < k_maxRecurrenceIterations) {
            ++iterations;
            const bool matches = matchesByMonth(current, rule.byMonth) && matchesMonthDay(current, rule.byMonthDay) &&
                                 matchesByDayFilter(current, rule.byDay);
            if (matches && !process(QDateTime(current, startTime, tz)))
                break;
            current = current.addDays(stepDays);
        }
    }

    [[nodiscard]] QList<int> weeklyWeekdays() const {
        QList<int> weekdays;
        if (rule.byDay.isEmpty()) {
            weekdays.append(startDate.dayOfWeek());
            return weekdays;
        }
        for (const auto& [dow, ordinal] : rule.byDay) {
            Q_UNUSED(ordinal)
            if (!weekdays.contains(dow))
                weekdays.append(dow);
        }
        std::ranges::sort(weekdays, [&](int a, int b) {
            return ((a - rule.weekStart + 7) % 7) < ((b - rule.weekStart + 7) % 7);
        });
        return weekdays;
    }

    bool processWeek(const QDate& weekStart, const QList<int>& weekdays) {
        for (const int dow : weekdays) {
            if (iterations >= k_maxRecurrenceIterations)
                break;
            const QDate candidateDate = weekStart.addDays((dow - rule.weekStart + 7) % 7);
            if (candidateDate < startDate)
                continue;
            if (!matchesByMonth(candidateDate, rule.byMonth) || !matchesMonthDay(candidateDate, rule.byMonthDay))
                continue;
            ++iterations;
            if (!process(QDateTime(candidateDate, startTime, tz)))
                return true;
        }
        return false;
    }

    void expandWeekly(const QDateTime& rangeEnd, const QDate& searchDate) {
        const QList<int> weekdays = weeklyWeekdays();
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
        while (iterations < k_maxRecurrenceIterations && safety < k_maxRecurrenceIterations * 4) {
            ++safety;
            if (rangeEndDate.isValid() && weekStart > rangeEndDate)
                break;
            if (untilDate.isValid() && weekStart > untilDate)
                break;
            if (processWeek(weekStart, weekdays))
                break;
            weekStart = weekStart.addDays(7LL * qMax(1, rule.interval));
        }
    }

    bool processMonth(const QDate& monthStart) {
        if (!matchesByMonth(monthStart, rule.byMonth))
            return false;
        const QSet<QDate> dates = monthDatesForRule(monthStart.year(), monthStart.month(), rule, startDate);
        QList<QDate> sorted(dates.begin(), dates.end());
        std::ranges::sort(sorted);
        for (const QDate& date : std::as_const(sorted)) {
            if (date < startDate)
                continue;
            if (iterations >= k_maxRecurrenceIterations)
                break;
            ++iterations;
            if (!process(QDateTime(date, startTime, tz)))
                return true;
        }
        return false;
    }

    void expandMonthly(const QDate& searchDate) {
        QDate monthStart(startDate.year(), startDate.month(), 1);
        if (rule.count < 0 && searchDate > monthStart) {
            const int diffMonths =
                (searchDate.year() - monthStart.year()) * 12 + (searchDate.month() - monthStart.month());
            const int jump = diffMonths / qMax(1, rule.interval);
            if (jump > 0)
                monthStart = monthStart.addMonths(jump * qMax(1, rule.interval));
        }

        int safety = 0;
        while (iterations < k_maxRecurrenceIterations && safety < k_maxRecurrenceIterations * 4) {
            ++safety;
            if (processMonth(monthStart))
                break;
            monthStart = monthStart.addMonths(qMax(1, rule.interval));
        }
    }

    [[nodiscard]] QSet<QDate> yearlyDates(int year) const {
        QSet<QDate> dates;
        if (!rule.byMonth.isEmpty()) {
            for (const int month : rule.byMonth) {
                if (month < 1 || month > 12)
                    continue;
                dates.unite(monthDatesForRule(year, month, rule, startDate));
            }
            return dates;
        }
        if (!rule.byDay.isEmpty()) {
            dates = yearByDayDates(year, rule);
            if (!rule.byMonthDay.isEmpty()) {
                QSet<QDate> intersection;
                for (const auto& date : std::as_const(dates)) {
                    if (matchesMonthDay(date, rule.byMonthDay))
                        intersection.insert(date);
                }
                dates = std::move(intersection);
            }
            return dates;
        }
        if (!rule.byMonthDay.isEmpty()) {
            for (int month = 1; month <= 12; ++month)
                dates.unite(monthDatesForRule(year, month, rule, startDate));
            return dates;
        }
        dates.insert(QDate(year, startDate.month(), startDate.day()));
        return dates;
    }

    bool processYear(int year) {
        const QSet<QDate> dates = yearlyDates(year);
        QList<QDate> sorted(dates.begin(), dates.end());
        std::ranges::sort(sorted);
        for (const QDate& date : std::as_const(sorted)) {
            if (!date.isValid() || date < startDate)
                continue;
            if (iterations >= k_maxRecurrenceIterations)
                break;
            ++iterations;
            if (!process(QDateTime(date, startTime, tz)))
                return true;
        }
        return false;
    }

    void expandYearly(const QDate& searchDate) {
        int year = startDate.year();
        if (rule.count < 0 && searchDate.year() > year) {
            const int diff = searchDate.year() - year;
            const int jump = diff / qMax(1, rule.interval);
            if (jump > 0)
                year += jump * qMax(1, rule.interval);
        }

        int safety = 0;
        while (iterations < k_maxRecurrenceIterations && safety < k_maxRecurrenceIterations * 2) {
            ++safety;
            if (processYear(year))
                break;
            year += qMax(1, rule.interval);
        }
    }
};

void expandRule(const QDateTime& dtStart, const RRule& rule, const QDateTime& rangeStart, const QDateTime& rangeEnd,
    int lookbackDays, const std::function<bool(const QDateTime&)>& onCandidate) {
    if (rule.freq.isEmpty() || !dtStart.isValid())
        return;

    RecurrenceExpander expander{
        .rule = rule,
        .onCandidate = onCandidate,
        .startDate = dtStart.date(),
        .startTime = dtStart.time(),
        .tz = dtStart.timeZone(),
    };

    const QDate searchDate = rangeStart.isValid()
                                 ? rangeStart.toTimeZone(expander.tz).date().addDays(-(qMax(0, lookbackDays) + 2))
                                 : expander.startDate;

    if (rule.freq == u"DAILY"_s) {
        expander.expandDaily(searchDate);
    } else if (rule.freq == u"WEEKLY"_s) {
        expander.expandWeekly(rangeEnd, searchDate);
    } else if (rule.freq == u"MONTHLY"_s) {
        expander.expandMonthly(searchDate);
    } else if (rule.freq == u"YEARLY"_s) {
        expander.expandYearly(searchDate);
    }
}

struct EventBuildState {
    std::optional<ParsedDate> dtStart;
    std::optional<ParsedDate> dtEnd;
    qint64 durationMs = -1;
    std::optional<ParsedDate> recurrenceId;
};

void applyExdate(RawEvent& raw, const ICalProperty& prop) {
    const auto tokens = prop.value.split(u',', Qt::SkipEmptyParts);
    for (const auto& token : tokens) {
        const auto parsed = parseICalDate(token, prop.params);
        if (parsed.valid)
            raw.exdates.insert(parsed.dt.toUTC().toMSecsSinceEpoch());
    }
}

bool applyRawEventTextProperty(RawEvent& raw, const ICalProperty& prop) {
    if (prop.name == u"UID"_s) {
        raw.uid = unescapeText(prop.value).trimmed();
        return true;
    }
    if (prop.name == u"SUMMARY"_s) {
        raw.summary = unescapeText(prop.value);
        return true;
    }
    if (prop.name == u"DESCRIPTION"_s) {
        raw.description = unescapeText(prop.value);
        return true;
    }
    if (prop.name == u"LOCATION"_s) {
        raw.location = unescapeText(prop.value);
        return true;
    }
    if (prop.name == u"URL"_s) {
        raw.url = prop.value.trimmed();
        return true;
    }
    if (prop.name == u"STATUS"_s) {
        raw.status = prop.value.trimmed().toUpper();
        return true;
    }
    if (prop.name == u"RRULE"_s) {
        raw.rruleText = prop.value.trimmed();
        return true;
    }
    return false;
}

bool applyRawEventDateProperty(RawEvent& raw, EventBuildState& state, const ICalProperty& prop) {
    if (prop.name == u"DTSTART"_s) {
        const auto parsed = parseICalDate(prop.value, prop.params);
        if (parsed.valid)
            state.dtStart = parsed;
        return true;
    }
    if (prop.name == u"DTEND"_s) {
        const auto parsed = parseICalDate(prop.value, prop.params);
        if (parsed.valid)
            state.dtEnd = parsed;
        return true;
    }
    if (prop.name == u"DURATION"_s) {
        state.durationMs = parseDurationMs(prop.value);
        return true;
    }
    if (prop.name == u"EXDATE"_s) {
        applyExdate(raw, prop);
        return true;
    }
    if (prop.name == u"RECURRENCE-ID"_s) {
        const auto parsed = parseICalDate(prop.value, prop.params);
        if (parsed.valid)
            state.recurrenceId = parsed;
        return true;
    }
    return false;
}

QDateTime resolveRawEventEnd(const RawEvent& raw, const EventBuildState& state) {
    if (state.dtEnd && state.dtEnd->valid)
        return state.dtEnd->dt;
    if (state.durationMs >= 0) {
        if (raw.allDay) {
            const qint64 days = qMax<qint64>(1, (state.durationMs + k_msPerDay - 1) / k_msPerDay);
            return { raw.start.date().addDays(days), QTime(0, 0), QTimeZone::systemTimeZone() };
        }
        return raw.start.addMSecs(state.durationMs);
    }
    if (raw.allDay)
        return { raw.start.date().addDays(1), QTime(0, 0), QTimeZone::systemTimeZone() };
    return raw.start;
}

std::optional<RawEvent> buildRawEvent(const QList<ICalProperty>& props) {
    RawEvent raw;
    EventBuildState state;
    for (const auto& prop : props) {
        if (applyRawEventTextProperty(raw, prop))
            continue;
        applyRawEventDateProperty(raw, state, prop);
    }

    if (!state.dtStart || !state.dtStart->valid)
        return std::nullopt;

    raw.start = state.dtStart->dt;
    raw.allDay = state.dtStart->isDate;
    raw.cancelled = raw.status == u"CANCELLED"_s;
    raw.end = resolveRawEventEnd(raw, state);
    if (raw.end < raw.start)
        raw.end = raw.start;

    if (state.recurrenceId && state.recurrenceId->valid) {
        raw.hasRecurrenceId = true;
        raw.recurrenceIdEpoch = state.recurrenceId->dt.toUTC().toMSecsSinceEpoch();
    }

    return raw;
}

struct VTodoBuildState {
    std::optional<ParsedDate> due;
    std::optional<ParsedDate> dtStart;
    int priority = 0;
    bool skip = false;
};

bool applyVTodoTextProperty(AgendaTask& task, VTodoBuildState& state, const ICalProperty& prop) {
    if (prop.name == u"UID"_s) {
        task.remoteId = unescapeText(prop.value).trimmed();
        return true;
    }
    if (prop.name == u"SUMMARY"_s) {
        task.content = unescapeText(prop.value);
        return true;
    }
    if (prop.name == u"DESCRIPTION"_s) {
        task.description = unescapeText(prop.value);
        return true;
    }
    if (prop.name == u"URL"_s) {
        task.url = prop.value.trimmed();
        return true;
    }
    if (prop.name == u"STATUS"_s) {
        const QString status = prop.value.trimmed().toUpper();
        if (status == u"COMPLETED"_s || status == u"CANCELLED"_s)
            state.skip = true;
        return true;
    }
    if (prop.name == u"CATEGORIES"_s) {
        const auto categories = splitEscapedCommas(prop.value);
        for (const auto& token : categories) {
            const QString category = unescapeText(token).trimmed();
            if (!category.isEmpty())
                task.labels.append(category);
        }
        return true;
    }
    return false;
}

bool applyVTodoDateProperty(VTodoBuildState& state, const ICalProperty& prop) {
    if (prop.name == u"DUE"_s) {
        const auto parsed = parseICalDate(prop.value, prop.params);
        if (parsed.valid)
            state.due = parsed;
        return true;
    }
    if (prop.name == u"DTSTART"_s) {
        const auto parsed = parseICalDate(prop.value, prop.params);
        if (parsed.valid)
            state.dtStart = parsed;
        return true;
    }
    if (prop.name == u"PRIORITY"_s) {
        state.priority = prop.value.trimmed().toInt();
        return true;
    }
    return false;
}

int mapVTodoPriority(int priority) {
    if (priority >= 1 && priority <= 4)
        return 4;
    if (priority == 5)
        return 3;
    if (priority >= 6 && priority <= 9)
        return 2;
    return 1;
}

void applyVTodoDue(AgendaTask& task, const VTodoBuildState& state) {
    const auto& dateSource = state.due ? state.due : state.dtStart;
    if (!dateSource || !dateSource->valid)
        return;
    if (dateSource->isDate) {
        task.dueDate = isoDate(dateSource->dt.date());
        return;
    }
    const QDateTime local = dateSource->dt.toLocalTime();
    task.dueDate = isoDate(local.date());
    if (local.time() != QTime(0, 0))
        task.dueTime = local.time().toString(u"HH:mm"_s);
}

QList<AgendaTask> parseVTodosFromProps(const QList<QList<ICalProperty>>& components) {
    QList<AgendaTask> tasks;
    for (const auto& props : components) {
        AgendaTask task;
        VTodoBuildState state;
        for (const auto& prop : props) {
            if (!applyVTodoTextProperty(task, state, prop))
                applyVTodoDateProperty(state, prop);
        }

        if (state.skip || (task.content.trimmed().isEmpty() && task.remoteId.isEmpty()))
            continue;

        task.priority = mapVTodoPriority(state.priority);
        applyVTodoDue(task, state);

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

struct ICalParseState {
    QList<QList<ICalProperty>> eventComponents;
    QList<QList<ICalProperty>> todoComponents;
    QList<ICalProperty> currentProps;
    bool inEvent = false;
    bool inTodo = false;
    int nestedDepth = 0;
};

void handleBeginComponent(ICalParseState& state, const QString& component, bool collectEvents, bool collectTodos) {
    const bool idle = !state.inEvent && !state.inTodo;
    if (idle && collectEvents && component == u"VEVENT"_s) {
        state.inEvent = true;
        state.nestedDepth = 0;
        state.currentProps.clear();
    } else if (idle && collectTodos && component == u"VTODO"_s) {
        state.inTodo = true;
        state.nestedDepth = 0;
        state.currentProps.clear();
    } else if (state.inEvent || state.inTodo) {
        ++state.nestedDepth;
    }
}

void handleEndComponent(ICalParseState& state, const QString& component) {
    if (state.inEvent && component == u"VEVENT"_s && state.nestedDepth == 0) {
        state.eventComponents.append(state.currentProps);
        state.inEvent = false;
        state.currentProps.clear();
    } else if (state.inTodo && component == u"VTODO"_s && state.nestedDepth == 0) {
        state.todoComponents.append(state.currentProps);
        state.inTodo = false;
        state.currentProps.clear();
    } else if ((state.inEvent || state.inTodo) && state.nestedDepth > 0) {
        --state.nestedDepth;
    }
}

ICalParseState parseICalComponents(const QString& ics, bool collectEvents, bool collectTodos) {
    ICalParseState state;
    const auto lines = unfoldLines(ics);
    for (const auto& line : lines) {
        const QString upper = line.trimmed().toUpper();
        if (upper.startsWith(u"BEGIN:"_s)) {
            handleBeginComponent(state, upper.mid(6), collectEvents, collectTodos);
        } else if (upper.startsWith(u"END:"_s)) {
            handleEndComponent(state, upper.mid(4));
        } else if ((state.inEvent || state.inTodo) && state.nestedDepth == 0) {
            const auto prop = parsePropertyLine(line);
            if (prop)
                state.currentProps.append(*prop);
        }
    }
    return state;
}

void collectRawEvents(
    const QList<QList<ICalProperty>>& eventComponents, QList<RawEvent>& masters, QHash<QString, RawEvent>& overrides) {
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
}

AgendaEvent makeAgendaEvent(const RawEvent& raw, const QDateTime& occurrenceStart, const QDateTime& occurrenceEnd,
    const QDate& endDate, const QDate& displayDate, const QString& baseId, const QString& suffix, bool recurring) {
    AgendaEvent event;
    event.uid = raw.uid;
    event.id = baseId + suffix;
    if (raw.allDay && (displayDate != occurrenceStart.date() || endDate > occurrenceStart.date()))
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
    return event;
}

struct OccurrenceAppender {
    QList<AgendaEvent>& events;
    const QDateTime& rangeStart;
    const QDateTime& rangeEnd;

    void append(const RawEvent& raw, const QDateTime& occurrenceStart, const QDateTime& occurrenceEnd,
        const QString& baseId, const QString& suffix, bool recurring) const {
        const QDate startDate = occurrenceStart.toLocalTime().date();
        QDate endDate = occurrenceEnd.toLocalTime().date();
        if (raw.allDay) {
            endDate = occurrenceEnd.date().addDays(-1);
            if (endDate < occurrenceStart.date())
                endDate = occurrenceStart.date();
        } else if (occurrenceEnd <= occurrenceStart) {
            endDate = startDate;
        }

        if (raw.allDay) {
            appendAllDay(raw, occurrenceStart, occurrenceEnd, endDate, baseId, suffix, recurring);
            return;
        }
        appendTimed(raw, occurrenceStart, occurrenceEnd, startDate, endDate, baseId, suffix, recurring);
    }

    void appendAllDay(const RawEvent& raw, const QDateTime& occurrenceStart, const QDateTime& occurrenceEnd,
        const QDate& endDate, const QString& baseId, const QString& suffix, bool recurring) const {
        const QDate firstDate = occurrenceStart.date();
        const QDate lastDate = endDate;
        for (QDate day = firstDate; day <= lastDate; day = day.addDays(1)) {
            const QDateTime dayStart(day, QTime(0, 0), QTimeZone::systemTimeZone());
            const QDateTime dayEnd(day.addDays(1), QTime(0, 0), QTimeZone::systemTimeZone());
            if (dayEnd <= rangeStart || dayStart >= rangeEnd)
                continue;
            events.append(
                makeAgendaEvent(raw, occurrenceStart, occurrenceEnd, endDate, day, baseId, suffix, recurring));
        }
    }

    void appendTimed(const RawEvent& raw, const QDateTime& occurrenceStart, const QDateTime& occurrenceEnd,
        const QDate& startDate, const QDate& endDate, const QString& baseId, const QString& suffix,
        bool recurring) const {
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
        events.append(
            makeAgendaEvent(raw, occurrenceStart, occurrenceEnd, endDate, displayDate, baseId, suffix, recurring));
    }
};

QString masterEventUid(const RawEvent& raw) {
    if (!raw.uid.isEmpty())
        return raw.uid;
    return u"evt-"_s + QString::number(qHash(raw.summary + u"|"_s + raw.start.toString(Qt::ISODate)), 16);
}

QString overrideEventUid(const RawEvent& raw) {
    if (!raw.uid.isEmpty())
        return raw.uid;
    return u"evt-"_s + QString::number(qHash(raw.summary + raw.start.toString(Qt::ISODate)), 16);
}

bool handleRecurrenceCandidate(const RawEvent& master, const QHash<QString, RawEvent>& overrides,
    const OccurrenceAppender& appender, const QString& uid, bool allDay, int allDayDuration, qint64 timedDurationMs,
    const QDateTime& rangeEnd, const QDateTime& candidate) {
    if (candidate >= rangeEnd)
        return false;
    const qint64 candidateEpoch = candidate.toUTC().toMSecsSinceEpoch();
    const QString overrideKey = master.uid + u"|"_s + QString::number(candidateEpoch);
    if (master.exdates.contains(candidateEpoch))
        return true;
    if (!master.uid.isEmpty() && overrides.contains(overrideKey))
        return true;

    const QDateTime occurrenceEnd =
        allDay ? QDateTime(candidate.date().addDays(allDayDuration), QTime(0, 0), QTimeZone::systemTimeZone())
               : candidate.addMSecs(timedDurationMs);
    appender.append(
        master, candidate, occurrenceEnd, uid, u"#"_s + QString::number(candidate.toUTC().toSecsSinceEpoch()), true);
    return true;
}

void expandMasterEvent(const RawEvent& master, const OccurrenceAppender& appender,
    const QHash<QString, RawEvent>& overrides, const QDateTime& rangeStart, const QDateTime& rangeEnd) {
    if (master.cancelled)
        return;
    const QString uid = masterEventUid(master);
    if (master.rruleText.isEmpty()) {
        appender.append(master, master.start, master.end, uid, {}, false);
        return;
    }
    const RRule rule = parseRRule(master.rruleText);
    if (rule.freq.isEmpty()) {
        appender.append(master, master.start, master.end, uid, {}, false);
        return;
    }

    const bool allDay = master.allDay;
    const int allDayDuration =
        allDay ? static_cast<int>(qMax<qsizetype>(1, master.start.date().daysTo(master.end.date()))) : 0;
    const qint64 timedDurationMs = qMax<qint64>(0, master.start.msecsTo(master.end));
    const int lookbackDays =
        allDay ? allDayDuration : static_cast<int>((timedDurationMs + k_msPerDay - 1) / k_msPerDay);

    expandRule(master.start, rule, rangeStart, rangeEnd, lookbackDays, [&](const QDateTime& candidate) {
        return handleRecurrenceCandidate(
            master, overrides, appender, uid, allDay, allDayDuration, timedDurationMs, rangeEnd, candidate);
    });
}

void appendOverrideEvents(const QHash<QString, RawEvent>& overrides, const OccurrenceAppender& appender) {
    for (const RawEvent& overrideEvent : std::as_const(overrides)) {
        if (overrideEvent.cancelled)
            continue;
        const QString uid = overrideEventUid(overrideEvent);
        appender.append(overrideEvent, overrideEvent.start, overrideEvent.end, uid,
            u"#"_s + QString::number(overrideEvent.recurrenceIdEpoch), false);
    }
}

void sortAgendaEvents(QList<AgendaEvent>& events) {
    std::ranges::sort(events, [](const AgendaEvent& a, const AgendaEvent& b) {
        if (a.displayDate != b.displayDate)
            return a.displayDate < b.displayDate;
        if (a.allDay != b.allDay)
            return a.allDay;
        if (a.start != b.start)
            return a.start < b.start;
        return a.summary < b.summary;
    });
}

QString foldedLineAt(const QStringList& lines, qsizetype& index) {
    QString line = lines.at(index);
    while (index + 1 < lines.size()) {
        const QString& next = lines.at(index + 1);
        if (next.isEmpty() || (next.at(0) != u' ' && next.at(0) != u'\t'))
            break;
        line += next.mid(1);
        ++index;
    }
    return line;
}

QString readVTodoUid(const QStringList& lines, qsizetype& index) {
    const auto prop = parsePropertyLine(foldedLineAt(lines, index));
    if (prop && prop->name == u"UID"_s)
        return unescapeText(prop->value).trimmed();
    return {};
}

void findVTodoCandidate(
    const QStringList& lines, qsizetype beginIndex, qsizetype& candidateEnd, QString& candidateUid) {
    candidateEnd = -1;
    candidateUid.clear();
    for (qsizetype j = beginIndex + 1; j < lines.size(); ++j) {
        const QString lineUpper = lines.at(j).trimmed().toUpper();
        if (lineUpper == u"END:VTODO"_s) {
            candidateEnd = j;
            return;
        }
        if (candidateUid.isEmpty())
            candidateUid = readVTodoUid(lines, j);
    }
}

struct VTodoSpan {
    int begin = -1;
    int end = -1;
};

VTodoSpan findTargetVTodoSpan(const QStringList& lines, const QString& uid) {
    for (qsizetype i = 0; i < lines.size(); ++i) {
        const QString upper = lines.at(i).trimmed().toUpper();
        if (upper != u"BEGIN:VTODO"_s)
            continue;

        qsizetype candidateEnd = -1;
        QString candidateUid;
        findVTodoCandidate(lines, i, candidateEnd, candidateUid);
        if (candidateEnd < 0)
            break;
        if (uid.isEmpty() || candidateUid == uid)
            return { .begin = static_cast<int>(i), .end = static_cast<int>(candidateEnd) };
        i = candidateEnd;
    }
    return {};
}

bool isFoldedContinuation(const QString& line) {
    return !line.isEmpty() && (line.at(0) == u' ' || line.at(0) == u'\t');
}

bool startsWithProperty(const QString& upper, const QString& name) {
    return upper.startsWith(name + u":"_s) || upper.startsWith(name + u";"_s);
}

bool isVTodoCompletionProperty(const QString& upper) {
    return startsWithProperty(upper, u"STATUS"_s) || startsWithProperty(upper, u"COMPLETED"_s) ||
           startsWithProperty(upper, u"PERCENT-COMPLETE"_s) || startsWithProperty(upper, u"DTSTAMP"_s);
}

class VTodoRewriter {
public:
    VTodoRewriter(const QStringList& lines, int beginIndex, int endIndex, const QString& stamp)
        : m_lines(lines)
        , m_beginIndex(beginIndex)
        , m_endIndex(endIndex)
        , m_stamp(stamp) {}

    QStringList run() {
        QStringList result;
        result.reserve(m_lines.size() + 4);
        for (int i = 0; i < m_lines.size(); ++i)
            appendLine(result, i);
        return result;
    }

private:
    bool shouldSkipLine(int index) {
        if (index <= m_beginIndex || index >= m_endIndex) {
            m_skipFolded = false;
            return false;
        }
        const QString& line = m_lines.at(index);
        if (m_skipFolded) {
            if (isFoldedContinuation(line))
                return true;
            m_skipFolded = false;
        }
        if (isVTodoCompletionProperty(line.trimmed().toUpper())) {
            m_skipFolded = true;
            return true;
        }
        return false;
    }

    void appendLine(QStringList& result, int index) {
        if (shouldSkipLine(index))
            return;
        if (index == m_endIndex) {
            result.append(u"STATUS:COMPLETED"_s);
            result.append(u"COMPLETED:"_s + m_stamp);
            result.append(u"PERCENT-COMPLETE:100"_s);
            result.append(u"DTSTAMP:"_s + m_stamp);
        }
        result.append(m_lines.at(index));
    }

    const QStringList& m_lines;
    const int m_beginIndex;
    const int m_endIndex;
    const QString& m_stamp;
    bool m_skipFolded = false;
};

} // namespace

QString formatICalUtc(const QDateTime& dateTime) {
    return dateTime.toUTC().toString(u"yyyyMMddTHHmmssZ"_s);
}

QList<AgendaEvent> parseICalEvents(const QString& ics, const QDateTime& rangeStart, const QDateTime& rangeEnd) {
    QList<AgendaEvent> events;
    if (ics.trimmed().isEmpty() || !rangeStart.isValid() || !rangeEnd.isValid() || rangeStart >= rangeEnd)
        return events;

    const ICalParseState state = parseICalComponents(ics, true, false);
    QList<RawEvent> masters;
    QHash<QString, RawEvent> overrides;
    collectRawEvents(state.eventComponents, masters, overrides);

    const OccurrenceAppender appender{ .events = events, .rangeStart = rangeStart, .rangeEnd = rangeEnd };
    for (const RawEvent& master : std::as_const(masters))
        expandMasterEvent(master, appender, overrides, rangeStart, rangeEnd);
    appendOverrideEvents(overrides, appender);

    sortAgendaEvents(events);
    return events;
}

QList<AgendaTask> parseICalTasks(const QString& ics) {
    if (ics.trimmed().isEmpty())
        return {};

    const ICalParseState state = parseICalComponents(ics, false, true);
    return parseVTodosFromProps(state.todoComponents);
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

    const VTodoSpan span = findTargetVTodoSpan(lines, uid);
    if (span.begin < 0 || span.end < 0)
        return rawIcs;

    const QString stamp = formatICalUtc(nowUtc);
    VTodoRewriter rewriter(lines, span.begin, span.end, stamp);
    QString output = rewriter.run().join(lineEnding);
    if (trailingNewline)
        output += lineEnding;
    return output;
}

} // namespace caelestia::shell::services::agenda
