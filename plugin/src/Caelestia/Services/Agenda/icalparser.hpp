#pragma once

#include <qdatetime.h>
#include <qlist.h>
#include <qstring.h>

#include "agendatypes.hpp"

namespace caelestia::shell::services::agenda {

[[nodiscard]] QList<AgendaEvent> parseICalEvents(
    const QString& ics, const QDateTime& rangeStart, const QDateTime& rangeEnd);
[[nodiscard]] QList<AgendaTask> parseICalTasks(const QString& ics);
[[nodiscard]] QString markVTodoCompleted(const QString& rawIcs, const QDateTime& nowUtc, const QString& uid = {});
[[nodiscard]] QString formatICalUtc(const QDateTime& dateTime);

} // namespace caelestia::shell::services::agenda
