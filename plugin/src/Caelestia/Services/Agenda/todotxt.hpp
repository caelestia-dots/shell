#pragma once

#include <qdatetime.h>
#include <qlist.h>
#include <qstring.h>

#include "agendatypes.hpp"

namespace caelestia::shell::services::agenda {

[[nodiscard]] QList<AgendaTask> parseTodoTxt(const QString& content, const QDate& today = QDate::currentDate());
bool completeTodoTxtFile(const QString& filePath, int lineIndex, const QString& expectedRawLine, const QDate& today,
    QString* error = nullptr);
bool addTodoTxtTask(const QString& filePath, const QString& text, const QDate& dueDate, const QString& project,
    int priority, QString* error = nullptr);
[[nodiscard]] QString defaultTodoTxtPath();

} // namespace caelestia::shell::services::agenda
