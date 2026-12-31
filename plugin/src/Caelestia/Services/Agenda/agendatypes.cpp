#include "agendatypes.hpp"

#include <qregularexpression.h>
#include <qvariantlist.h>

namespace caelestia::shell::services::agenda {

using Qt::StringLiterals::operator""_s;

QString isoDate(const QDate& date) {
    return date.isValid() ? date.toString(u"yyyy-MM-dd"_s) : QString();
}

QDate parseIsoDate(const QString& text) {
    return QDate::fromString(text.trimmed(), Qt::ISODate);
}

bool isValidHexColor(const QString& color) {
    static const QRegularExpression k_re(u"^#[0-9a-fA-F]{6}$"_s);
    return k_re.match(color.trimmed()).hasMatch();
}

QVariantMap eventToMap(const AgendaEvent& event) {
    QVariantMap map;
    map.insert(u"id"_s, event.id);
    map.insert(u"uid"_s, event.uid);
    map.insert(u"sourceId"_s, event.sourceId);
    map.insert(u"calendar"_s, event.calendar);
    map.insert(u"color"_s, event.color);
    map.insert(u"summary"_s, event.summary);
    map.insert(u"description"_s, event.description);
    map.insert(u"location"_s, event.location);
    map.insert(u"url"_s, event.url);
    map.insert(u"start"_s, event.start.toString(Qt::ISODateWithMs));
    map.insert(u"end"_s, event.end.toString(Qt::ISODateWithMs));
    map.insert(u"allDay"_s, event.allDay);
    map.insert(u"recurring"_s, event.recurring);
    map.insert(u"date"_s, isoDate(event.displayDate));
    map.insert(u"endDate"_s, isoDate(event.endDate));
    map.insert(u"time"_s, event.allDay ? QString() : event.start.toLocalTime().time().toString(u"HH:mm"_s));
    map.insert(u"endTime"_s, event.allDay ? QString() : event.end.toLocalTime().time().toString(u"HH:mm"_s));
    return map;
}

AgendaEvent eventFromMap(const QVariantMap& map) {
    AgendaEvent event;
    event.id = map.value(u"id"_s).toString();
    event.uid = map.value(u"uid"_s).toString();
    event.sourceId = map.value(u"sourceId"_s).toString();
    event.calendar = map.value(u"calendar"_s).toString();
    event.color = map.value(u"color"_s).toString();
    event.summary = map.value(u"summary"_s).toString();
    event.description = map.value(u"description"_s).toString();
    event.location = map.value(u"location"_s).toString();
    event.url = map.value(u"url"_s).toString();
    event.start = QDateTime::fromString(map.value(u"start"_s).toString(), Qt::ISODateWithMs);
    event.end = QDateTime::fromString(map.value(u"end"_s).toString(), Qt::ISODateWithMs);
    event.allDay = map.value(u"allDay"_s).toBool();
    event.recurring = map.value(u"recurring"_s).toBool();
    event.displayDate = parseIsoDate(map.value(u"date"_s).toString());
    event.endDate = parseIsoDate(map.value(u"endDate"_s).toString());
    if (!event.endDate.isValid())
        event.endDate = event.displayDate;
    return event;
}

QVariantMap taskToMap(const AgendaTask& task, const QDate& today) {
    QVariantMap map;
    const QDate due = parseIsoDate(task.dueDate);
    const bool overdue = due.isValid() && today.isValid() && due < today;

    QVariantList labels;
    labels.reserve(task.labels.size());
    for (const auto& label : task.labels)
        labels.append(label);

    map.insert(u"id"_s, task.id);
    map.insert(u"sourceId"_s, task.sourceId);
    map.insert(u"sourceName"_s, task.sourceName);
    map.insert(u"content"_s, task.content);
    map.insert(u"description"_s, task.description);
    map.insert(u"project"_s, task.project);
    map.insert(u"labels"_s, labels);
    map.insert(u"date"_s, task.dueDate);
    map.insert(u"time"_s, task.dueTime);
    map.insert(u"priority"_s, task.priority);
    map.insert(u"overdue"_s, overdue);
    map.insert(u"readOnly"_s, task.readOnly);
    map.insert(u"url"_s, task.url);
    return map;
}

QVariantMap taskToCacheMap(const AgendaTask& task) {
    QVariantMap map = taskToMap(task, QDate());
    map.insert(u"_kind"_s, task.kind);
    map.insert(u"_lineIndex"_s, task.lineIndex);
    map.insert(u"_rawLine"_s, task.rawLine);
    map.insert(u"_href"_s, task.href);
    map.insert(u"_etag"_s, task.etag);
    map.insert(u"_rawIcs"_s, task.rawIcs);
    map.insert(u"_projectId"_s, task.projectId);
    map.insert(u"_remoteId"_s, task.remoteId);
    map.insert(u"_sourceUrl"_s, task.sourceUrl);
    map.insert(u"_username"_s, task.username);
    map.insert(u"_secretKey"_s, task.secretKey);
    return map;
}

AgendaTask taskFromMap(const QVariantMap& map) {
    AgendaTask task;
    task.id = map.value(u"id"_s).toString();
    task.sourceId = map.value(u"sourceId"_s).toString();
    task.sourceName = map.value(u"sourceName"_s).toString();
    task.content = map.value(u"content"_s).toString();
    task.description = map.value(u"description"_s).toString();
    task.project = map.value(u"project"_s).toString();
    const auto labels = map.value(u"labels"_s).toList();
    for (const auto& label : labels)
        task.labels.append(label.toString());
    task.dueDate = map.value(u"date"_s).toString();
    task.dueTime = map.value(u"time"_s).toString();
    task.priority = map.value(u"priority"_s).toInt();
    if (task.priority < 1 || task.priority > 4)
        task.priority = 1;
    task.overdue = map.value(u"overdue"_s).toBool();
    task.readOnly = map.value(u"readOnly"_s).toBool();
    task.url = map.value(u"url"_s).toString();

    task.kind = map.value(u"_kind"_s).toString();
    task.lineIndex = map.value(u"_lineIndex"_s, -1).toInt();
    task.rawLine = map.value(u"_rawLine"_s).toString();
    task.href = map.value(u"_href"_s).toString();
    task.etag = map.value(u"_etag"_s).toString();
    task.rawIcs = map.value(u"_rawIcs"_s).toString();
    task.projectId = map.value(u"_projectId"_s).toString();
    task.remoteId = map.value(u"_remoteId"_s).toString();
    task.sourceUrl = map.value(u"_sourceUrl"_s).toString();
    task.username = map.value(u"_username"_s).toString();
    task.secretKey = map.value(u"_secretKey"_s).toString();
    return task;
}

} // namespace caelestia::shell::services::agenda
