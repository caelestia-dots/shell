#include "todotxt.hpp"

#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qregularexpression.h>
#include <qsavefile.h>

#include <utility>

namespace caelestia::shell::services::agenda {

using Qt::StringLiterals::operator""_s;

namespace {

QStringList splitLines(const QString& content, bool* trailingNewline) {
    QString normalized = content;
    normalized.replace(u"\r\n"_s, u"\n"_s);
    normalized.replace(u'\r', u'\n');
    QStringList lines = normalized.split(u'\n');
    bool trailing = false;
    if (!lines.isEmpty() && lines.last().isEmpty()) {
        trailing = true;
        lines.removeLast();
    }
    if (trailingNewline)
        *trailingNewline = trailing;
    return lines;
}

bool writeFileAtomic(const QString& filePath, const QString& content, QString* error) {
    const QString dirPath = QFileInfo(filePath).absolutePath();
    if (!dirPath.isEmpty() && !QDir().mkpath(dirPath)) {
        if (error)
            *error = u"Unable to create task directory"_s;
        return false;
    }

    QSaveFile file(filePath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        if (error)
            *error = u"Unable to open task file for writing"_s;
        return false;
    }
    file.write(content.toUtf8());
    if (!file.commit()) {
        if (error)
            *error = u"Unable to save task file"_s;
        return false;
    }
    return true;
}

bool applyTodoTxtToken(const QString& token, AgendaTask& task) {
    if (token.startsWith(u'+') && token.size() > 1) {
        if (task.project.isEmpty())
            task.project = token.mid(1);
        return false;
    }
    if (token.startsWith(u'@') && token.size() > 1) {
        task.labels.append(token.mid(1));
        return false;
    }
    if (token.startsWith(u"due:"_s, Qt::CaseInsensitive)) {
        const QDate due = QDate::fromString(token.mid(4), u"yyyy-MM-dd"_s);
        if (due.isValid())
            task.dueDate = isoDate(due);
        return false;
    }
    return true;
}

AgendaTask parseTodoTxtLine(const QString& rawLine, int lineIndex, const QDate& today) {
    static const QRegularExpression k_priorityRe(u"^\\(([A-Za-z])\\)\\s*"_s);
    static const QRegularExpression k_whitespaceRe(u"\\s+"_s);

    AgendaTask task;
    task.id = QString::number(lineIndex);
    task.remoteId = task.id;
    task.lineIndex = lineIndex;
    task.rawLine = rawLine;
    task.kind = u"local"_s;

    const QString line = rawLine.trimmed();
    QString working = line;
    const auto priorityMatch = k_priorityRe.match(working);
    if (priorityMatch.hasMatch()) {
        const QChar letter = priorityMatch.captured(1).at(0).toUpper();
        if (letter == u'A')
            task.priority = 4;
        else if (letter == u'B')
            task.priority = 3;
        else if (letter == u'C')
            task.priority = 2;
        else
            task.priority = 1;
        working = working.mid(priorityMatch.capturedLength()).trimmed();
    } else {
        task.priority = 1;
    }

    QStringList contentTokens;
    const QStringList tokens = working.split(k_whitespaceRe, Qt::SkipEmptyParts);
    for (const QString& token : tokens) {
        if (applyTodoTxtToken(token, task))
            contentTokens.append(token);
    }

    task.content = contentTokens.join(u' ');
    if (task.content.isEmpty())
        task.content = std::move(working);

    const QDate due = parseIsoDate(task.dueDate);
    task.overdue = due.isValid() && today.isValid() && due < today;
    return task;
}

int findTodoTxtTargetIndex(const QStringList& lines, int lineIndex, const QString& expectedRawLine) {
    QString expected = expectedRawLine;
    expected.remove(u'\r');
    const auto matchesExpected = [&expected](const QString& line) {
        QString cleaned = line;
        cleaned.remove(u'\r');
        return !expected.isEmpty() && cleaned == expected;
    };

    if (lineIndex >= 0 && lineIndex < lines.size() && matchesExpected(lines.at(lineIndex)))
        return lineIndex;
    for (int i = 0; i < lines.size(); ++i) {
        const QString trimmed = lines.at(i).trimmed();
        if (trimmed.isEmpty() || trimmed.startsWith(u"x "_s))
            continue;
        if (matchesExpected(lines.at(i)))
            return i;
    }
    return -1;
}

} // namespace

QString defaultTodoTxtPath() {
    QString dataHome = qEnvironmentVariable("XDG_DATA_HOME");
    if (dataHome.isEmpty())
        dataHome = QDir::homePath() + u"/.local/share"_s;
    return dataHome + u"/caelestia/todo.txt"_s;
}

QList<AgendaTask> parseTodoTxt(const QString& content, const QDate& today) {
    QList<AgendaTask> tasks;
    bool trailing = false;
    const QStringList lines = splitLines(content, &trailing);
    Q_UNUSED(trailing)

    for (int lineIndex = 0; lineIndex < lines.size(); ++lineIndex) {
        const QString line = lines.at(lineIndex).trimmed();
        if (line.isEmpty() || line.startsWith(u"x "_s))
            continue;
        tasks.append(parseTodoTxtLine(lines.at(lineIndex), lineIndex, today));
    }

    return tasks;
}

bool completeTodoTxtFile(
    const QString& filePath, int lineIndex, const QString& expectedRawLine, const QDate& today, QString* error) {
    if (filePath.isEmpty()) {
        if (error)
            *error = u"Task file path is empty"_s;
        return false;
    }

    QFile file(filePath);
    if (!file.open(QIODevice::ReadOnly)) {
        if (error)
            *error = u"Unable to read task file"_s;
        return false;
    }
    const QString content = QString::fromUtf8(file.readAll());
    file.close();

    bool trailing = false;
    QStringList lines = splitLines(content, &trailing);

    const int targetIndex = findTodoTxtTargetIndex(lines, lineIndex, expectedRawLine);

    if (targetIndex < 0) {
        if (error)
            *error = u"Task no longer exists or its content changed"_s;
        return false;
    }

    const QString original = lines.at(targetIndex);
    if (original.trimmed().isEmpty()) {
        if (error)
            *error = u"Task no longer exists"_s;
        return false;
    }
    if (original.trimmed().startsWith(u"x "_s))
        return true;

    const QDate effectiveToday = today.isValid() ? today : QDate::currentDate();
    lines[targetIndex] = u"x "_s + isoDate(effectiveToday) + u" "_s + original;

    QString output = lines.join(u'\n');
    if (trailing || !output.isEmpty())
        output += u'\n';
    return writeFileAtomic(filePath, output, error);
}

bool addTodoTxtTask(const QString& filePath, const QString& text, const QDate& dueDate, const QString& project,
    int priority, QString* error) {
    if (filePath.isEmpty()) {
        if (error)
            *error = u"Task file path is empty"_s;
        return false;
    }

    QString cleanText = text;
    cleanText.replace(u'\n', u' ');
    cleanText.replace(u'\r', u' ');
    cleanText = cleanText.trimmed();
    if (cleanText.isEmpty()) {
        if (error)
            *error = u"Task text is empty"_s;
        return false;
    }

    QStringList parts;
    if (priority >= 4)
        parts.append(u"(A)"_s);
    else if (priority == 3)
        parts.append(u"(B)"_s);
    else if (priority == 2)
        parts.append(u"(C)"_s);

    parts.append(cleanText);

    if (dueDate.isValid())
        parts.append(u"due:"_s + isoDate(dueDate));

    QString cleanProject = project.trimmed();
    if (cleanProject.startsWith(u'+'))
        cleanProject = cleanProject.mid(1);
    static const QRegularExpression k_whitespaceRe(u"\\s+"_s);
    cleanProject.replace(k_whitespaceRe, u"_"_s);
    if (!cleanProject.isEmpty())
        parts.append(u'+' + cleanProject);

    const QString newLine = parts.join(u' ');

    QString existing;
    QFile file(filePath);
    if (file.exists()) {
        if (!file.open(QIODevice::ReadOnly)) {
            if (error)
                *error = u"Unable to read task file"_s;
            return false;
        }
        existing = QString::fromUtf8(file.readAll());
        file.close();
    }

    if (!existing.isEmpty() && !existing.endsWith(u'\n'))
        existing += u'\n';
    existing += newLine + u'\n';

    return writeFileAtomic(filePath, existing, error);
}

} // namespace caelestia::shell::services::agenda
