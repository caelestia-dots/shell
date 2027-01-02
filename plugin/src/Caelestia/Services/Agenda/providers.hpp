#pragma once

#include <qdatetime.h>
#include <qhash.h>
#include <qjsonarray.h>
#include <qjsonobject.h>
#include <qlist.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qurl.h>

#include "agendatypes.hpp"

namespace caelestia::shell::services::agenda {

[[nodiscard]] bool isValidHttpUrl(const QUrl& url);
[[nodiscard]] bool isSameOrigin(const QUrl& a, const QUrl& b);

struct CalDavItem {
    QString href;
    QString etag;
    QString calendarData;
};

[[nodiscard]] QList<CalDavItem> parseCalDavMultiStatus(const QString& xml);

[[nodiscard]] QHash<QString, QString> parseTodoistProjects(const QJsonArray& projectsJson);
[[nodiscard]] QList<AgendaTask> parseTodoistTasks(const QJsonArray& tasksJson,
    const QHash<QString, QString>& projectsMap, const QStringList& readOnlyProjects, const QDate& today);

[[nodiscard]] QHash<QString, QString> parseVikunjaProjects(const QJsonArray& projectsJson);
[[nodiscard]] QList<AgendaTask> parseVikunjaTasks(const QJsonArray& tasksJson,
    const QHash<QString, QString>& projectsMap, const QStringList& readOnlyProjects, const QDate& today);

[[nodiscard]] QList<AgendaTask> parseTickTickTasks(const QJsonObject& projectDataJson, const QString& projectName,
    const QStringList& readOnlyProjects, const QDate& today);

} // namespace caelestia::shell::services::agenda
