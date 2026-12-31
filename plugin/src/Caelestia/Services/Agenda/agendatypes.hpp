#pragma once

#include <qdatetime.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qvariantmap.h>

namespace caelestia::shell::services::agenda {

struct AgendaEvent {
    QString id;
    QString uid;
    QString sourceId;
    QString calendar;
    QString color;
    QString summary;
    QString description;
    QString location;
    QString url;
    QDateTime start;
    QDateTime end;
    bool allDay = false;
    bool recurring = false;
    QDate displayDate;
    QDate endDate;
};

struct AgendaTask {
    QString id;
    QString sourceId;
    QString sourceName;
    QString content;
    QString description;
    QString project;
    QStringList labels;
    QString dueDate;
    QString dueTime;
    int priority = 1;
    bool overdue = false;
    bool readOnly = false;
    QString url;

    // Internal completion metadata, never exposed to QML
    QString kind;
    int lineIndex = -1;
    QString rawLine;
    QString href;
    QString etag;
    QString rawIcs;
    QString projectId;
    QString remoteId;
    QString sourceUrl;
    QString username;
    QString secretKey;
};

[[nodiscard]] QString isoDate(const QDate& date);
[[nodiscard]] QDate parseIsoDate(const QString& text);
[[nodiscard]] bool isValidHexColor(const QString& color);

[[nodiscard]] QVariantMap eventToMap(const AgendaEvent& event);
[[nodiscard]] AgendaEvent eventFromMap(const QVariantMap& map);
[[nodiscard]] QVariantMap taskToMap(const AgendaTask& task, const QDate& today);
[[nodiscard]] QVariantMap taskToCacheMap(const AgendaTask& task);
[[nodiscard]] AgendaTask taskFromMap(const QVariantMap& map);

} // namespace caelestia::shell::services::agenda
