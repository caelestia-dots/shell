#include "providers.hpp"

#include <qdatetime.h>
#include <qjsonvalue.h>
#include <qregularexpression.h>
#include <qxmlstream.h>

#include <algorithm>

namespace caelestia::shell::services::agenda {

using Qt::StringLiterals::operator""_s;

namespace {

bool isDavNamespace(const QStringView& ns) {
    return ns.isEmpty() || ns == u"DAV:"_s;
}

bool isCalDavNamespace(const QStringView& ns) {
    return ns.isEmpty() || ns == u"urn:ietf:params:xml:ns:caldav"_s;
}

QString jsonIdToString(const QJsonValue& value) {
    if (value.isString())
        return value.toString();
    if (value.isDouble())
        return QString::number(static_cast<qint64>(value.toDouble()));
    return {};
}

bool isReadOnlyProject(const QString& project, const QStringList& readOnlyProjects) {
    const QString trimmed = project.trimmed();
    if (trimmed.isEmpty())
        return false;
    return std::ranges::any_of(readOnlyProjects, [&trimmed](const QString& entry) {
        return entry.trimmed().compare(trimmed, Qt::CaseInsensitive) == 0;
    });
}

int effectivePort(const QUrl& url) {
    if (url.port() != -1)
        return url.port();
    return url.scheme().compare(u"https"_s, Qt::CaseInsensitive) == 0 ? 443 : 80;
}

void applyDueIso(const QString& raw, bool allDay, AgendaTask& task) {
    QString value = raw.trimmed();
    if (value.isEmpty())
        return;
    if (value.startsWith(u"0001-01-01"_s))
        return;

    if (allDay) {
        const QDate dateOnly = QDate::fromString(value.left(10), u"yyyy-MM-dd"_s);
        if (dateOnly.isValid() && dateOnly.year() > 1) {
            task.dueDate = isoDate(dateOnly);
            return;
        }
    }

    static const QRegularExpression k_offsetRe(u"([+-]\\d{2})(\\d{2})$"_s);
    if (k_offsetRe.match(value).hasMatch())
        value.replace(k_offsetRe, u"\\1:\\2"_s);

    QDateTime dt = QDateTime::fromString(value, Qt::ISODateWithMs);
    if (!dt.isValid())
        dt = QDateTime::fromString(value, Qt::ISODate);
    if (dt.isValid()) {
        const QDateTime local = dt.toLocalTime();
        if (local.date().year() > 1) {
            task.dueDate = isoDate(local.date());
            if (!allDay && local.time() != QTime(0, 0))
                task.dueTime = local.time().toString(u"HH:mm"_s);
        }
        return;
    }

    const QDate date = QDate::fromString(value.left(10), u"yyyy-MM-dd"_s);
    if (date.isValid() && date.year() > 1)
        task.dueDate = isoDate(date);
}

void applyDueDateOnly(const QString& raw, AgendaTask& task) {
    const QString value = raw.trimmed();
    if (value.isEmpty())
        return;
    if (value.size() >= 10 && !value.contains(u'T')) {
        const QDate date = QDate::fromString(value.left(10), u"yyyy-MM-dd"_s);
        if (date.isValid()) {
            task.dueDate = isoDate(date);
            return;
        }
    }
    applyDueIso(value, true, task);
}

QStringList stringArrayFromJson(const QJsonValue& value) {
    QStringList result;
    if (!value.isArray())
        return result;
    const QJsonArray array = value.toArray();
    for (const auto& entry : array) {
        if (entry.isString()) {
            const QString text = entry.toString().trimmed();
            if (!text.isEmpty())
                result.append(text);
        } else if (entry.isObject()) {
            const auto obj = entry.toObject();
            QString text = obj.value(u"title"_s).toString();
            if (text.isEmpty())
                text = obj.value(u"name"_s).toString();
            if (text.isEmpty())
                text = obj.value(u"label"_s).toString();
            if (!text.isEmpty())
                result.append(text);
        }
    }
    return result;
}

int mapVikunjaPriority(int priority) {
    if (priority <= 0)
        return 1;
    if (priority == 1)
        return 2;
    if (priority == 2)
        return 3;
    return 4;
}

int mapTickTickPriority(int priority) {
    switch (priority) {
    case 0:
        return 1;
    case 1:
    case 2:
        return 2;
    case 3:
    case 4:
        return 3;
    case 5:
        return 4;
    default:
        return priority > 5 ? 4 : 1;
    }
}

void parseCalDavResponseElement(
    QXmlStreamReader& reader, CalDavItem& current, const QStringView name, const QStringView ns) {
    if (name == u"href"_s && isDavNamespace(ns)) {
        if (current.href.isEmpty())
            current.href = reader.readElementText().trimmed();
    } else if (name == u"getetag"_s && isDavNamespace(ns)) {
        current.etag = reader.readElementText().trimmed();
    } else if (name == u"calendar-data"_s && isCalDavNamespace(ns)) {
        current.calendarData = reader.readElementText();
    }
}

} // namespace

bool isValidHttpUrl(const QUrl& url) {
    if (!url.isValid())
        return false;
    const QString scheme = url.scheme().toLower();
    if (scheme != u"http"_s && scheme != u"https"_s)
        return false;
    return !url.host().isEmpty();
}

bool isSameOrigin(const QUrl& a, const QUrl& b) {
    if (!isValidHttpUrl(a) || !isValidHttpUrl(b))
        return false;
    return a.scheme().compare(b.scheme(), Qt::CaseInsensitive) == 0 &&
           a.host().compare(b.host(), Qt::CaseInsensitive) == 0 && effectivePort(a) == effectivePort(b);
}

QList<CalDavItem> parseCalDavMultiStatus(const QString& xml) {
    QList<CalDavItem> items;
    QXmlStreamReader reader(xml);
    CalDavItem current;
    bool inResponse = false;

    while (!reader.atEnd()) {
        reader.readNext();

        if (reader.isStartElement()) {
            const QStringView name = reader.name();
            const QStringView ns = reader.namespaceUri();
            if (name == u"response"_s && isDavNamespace(ns)) {
                current = {};
                inResponse = true;
            } else if (inResponse) {
                parseCalDavResponseElement(reader, current, name, ns);
            }
        } else if (reader.isEndElement() && reader.name() == u"response"_s && isDavNamespace(reader.namespaceUri()) &&
                   inResponse) {
            if (!current.href.isEmpty() || !current.calendarData.isEmpty())
                items.append(current);
            inResponse = false;
            current = {};
        }
    }

    return items;
}

QHash<QString, QString> parseTodoistProjects(const QJsonArray& projectsJson) {
    QHash<QString, QString> projects;
    for (const auto& value : projectsJson) {
        const auto obj = value.toObject();
        const QString id = jsonIdToString(obj.value(u"id"_s));
        if (!id.isEmpty())
            projects.insert(id, obj.value(u"name"_s).toString());
    }
    return projects;
}

QList<AgendaTask> parseTodoistTasks(const QJsonArray& tasksJson, const QHash<QString, QString>& projectsMap,
    const QStringList& readOnlyProjects, const QDate& today) {
    QList<AgendaTask> tasks;
    for (const auto& value : tasksJson) {
        const auto obj = value.toObject();
        if (obj.value(u"checked"_s).toBool() || obj.value(u"completed"_s).toBool())
            continue;

        AgendaTask task;
        task.kind = u"todoist"_s;
        task.remoteId = jsonIdToString(obj.value(u"id"_s));
        task.id = task.remoteId;
        task.content = obj.value(u"content"_s).toString();
        if (task.content.trimmed().isEmpty())
            task.content = obj.value(u"description"_s).toString();
        task.description = obj.value(u"description"_s).toString();
        task.project = projectsMap.value(jsonIdToString(obj.value(u"project_id"_s)));
        task.labels = stringArrayFromJson(obj.value(u"labels"_s));
        task.priority = qBound(1, obj.value(u"priority"_s).toInt(1), 4);
        task.readOnly = isReadOnlyProject(task.project, readOnlyProjects);
        task.url = obj.value(u"url"_s).toString();
        if (task.url.isEmpty() && !task.remoteId.isEmpty())
            task.url = u"https://todoist.com/app/task/"_s + task.remoteId;

        const QJsonValue dueValue = obj.value(u"due"_s);
        if (dueValue.isObject()) {
            const auto due = dueValue.toObject();
            const QString dateTime = due.value(u"datetime"_s).toString();
            const QString date = due.value(u"date"_s).toString();
            if (!dateTime.isEmpty())
                applyDueIso(dateTime, false, task);
            else if (!date.isEmpty())
                applyDueDateOnly(date, task);
        } else if (dueValue.isString()) {
            applyDueDateOnly(dueValue.toString(), task);
        }

        const QDate dueDate = parseIsoDate(task.dueDate);
        task.overdue = dueDate.isValid() && today.isValid() && dueDate < today;
        tasks.append(task);
    }
    return tasks;
}

QHash<QString, QString> parseVikunjaProjects(const QJsonArray& projectsJson) {
    QHash<QString, QString> projects;
    for (const auto& value : projectsJson) {
        const auto obj = value.toObject();
        const QString id = jsonIdToString(obj.value(u"id"_s));
        if (!id.isEmpty()) {
            QString title = obj.value(u"title"_s).toString();
            if (title.isEmpty())
                title = obj.value(u"name"_s).toString();
            projects.insert(id, title);
        }
    }
    return projects;
}

QList<AgendaTask> parseVikunjaTasks(const QJsonArray& tasksJson, const QHash<QString, QString>& projectsMap,
    const QStringList& readOnlyProjects, const QDate& today) {
    QList<AgendaTask> tasks;
    for (const auto& value : tasksJson) {
        const auto obj = value.toObject();
        if (obj.value(u"done"_s).toBool())
            continue;

        AgendaTask task;
        task.kind = u"vikunja"_s;
        task.remoteId = jsonIdToString(obj.value(u"id"_s));
        task.id = task.remoteId;
        task.content = obj.value(u"title"_s).toString();
        task.description = obj.value(u"description"_s).toString();
        const QString projectId = jsonIdToString(obj.value(u"project_id"_s));
        task.project = projectsMap.value(projectId);
        task.labels = stringArrayFromJson(obj.value(u"labels"_s));
        task.priority = mapVikunjaPriority(obj.value(u"priority"_s).toInt(0));
        task.readOnly = isReadOnlyProject(task.project, readOnlyProjects);
        task.url = obj.value(u"url"_s).toString();

        const QJsonValue dueValue = obj.value(u"due_date"_s);
        if (dueValue.isString() && !dueValue.toString().trimmed().startsWith(u"0001-01-01"_s))
            applyDueIso(dueValue.toString(), false, task);

        const QDate dueDate = parseIsoDate(task.dueDate);
        task.overdue = dueDate.isValid() && today.isValid() && dueDate < today;
        tasks.append(task);
    }
    return tasks;
}

QList<AgendaTask> parseTickTickTasks(const QJsonObject& projectDataJson, const QString& projectName,
    const QStringList& readOnlyProjects, const QDate& today) {
    QList<AgendaTask> tasks;
    const auto taskArray = projectDataJson.value(u"tasks"_s).toArray();
    for (const auto& value : taskArray) {
        const auto obj = value.toObject();
        if (obj.value(u"status"_s).toInt(0) == 2)
            continue;
        if (!obj.value(u"completedTime"_s).toString().isEmpty())
            continue;

        AgendaTask task;
        task.kind = u"ticktick"_s;
        task.remoteId = jsonIdToString(obj.value(u"id"_s));
        task.id = task.remoteId;
        task.content = obj.value(u"title"_s).toString();
        task.description = obj.value(u"content"_s).toString();
        task.project = projectName;
        QString projectId = obj.value(u"projectId"_s).toString();
        if (projectId.isEmpty())
            projectId = projectDataJson.value(u"projectId"_s).toString();
        if (!projectId.isEmpty())
            task.projectId = projectId;
        task.labels = stringArrayFromJson(obj.value(u"tags"_s));
        task.priority = mapTickTickPriority(obj.value(u"priority"_s).toInt(0));
        task.readOnly = isReadOnlyProject(projectName, readOnlyProjects);

        const bool allDay = obj.value(u"isAllDay"_s).toBool();
        const QJsonValue dueValue = obj.value(u"dueDate"_s);
        if (dueValue.isString())
            applyDueIso(dueValue.toString(), allDay, task);

        const QDate dueDate = parseIsoDate(task.dueDate);
        task.overdue = dueDate.isValid() && today.isValid() && dueDate < today;
        tasks.append(task);
    }
    return tasks;
}

} // namespace caelestia::shell::services::agenda
