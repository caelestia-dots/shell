#include <qdatetime.h>
#include <qdir.h>
#include <qelapsedtimer.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qtemporarydir.h>
#include <qtest.h>
#include <qtimezone.h>

#include "Agenda/agendatypes.hpp"
#include "Agenda/icalparser.hpp"
#include "Agenda/providers.hpp"
#include "Agenda/secretstore.hpp"
#include "Agenda/todotxt.hpp"

using namespace caelestia::shell::services::agenda;
using Qt::StringLiterals::operator""_s;

namespace {

QDateTime localMidnight(const QDate& date) {
    return QDateTime(date, QTime(0, 0), QTimeZone::systemTimeZone());
}

QList<QDate> eventDates(const QList<AgendaEvent>& events) {
    QList<QDate> dates;
    dates.reserve(events.size());
    for (const auto& event : events)
        dates.append(event.displayDate);
    return dates;
}

QString makeIcs(const QString& body) {
    return u"BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Test//Test//EN\r\n"_s + body + u"END:VCALENDAR\r\n"_s;
}

} // namespace

class TestAgenda : public QObject {
    Q_OBJECT

private slots:
    void testLineUnfoldingAndUnescaping();
    void testDateTypes();
    void testRecurrence();
    void testWeeklyImpossibleRule();
    void testByDayExtremeOrdinal();
    void testVTodoAndMarkCompleted();
    void testMarkVTodoCompletedUidAndFolding();
    void testMarkVTodoCompletedFoldedUid();
    void testTodoTxt();
    void testTodoTxtRawLineCompletion();
    void testProviders();
    void testUrlOriginHelpers();
    void testVikunjaUndatedTask();
    void testTickTickProjectId();
    void testSecretStore();
    void testSecretStoreCorruptedJson();
    void testSecretStoreRevisionGuard();
    void testSecretStoreCorruptedFileNotCached();
};

void TestAgenda::testLineUnfoldingAndUnescaping() {
    const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                "UID:unfold-1\r\n"
                                "DTSTART:20250102T100000Z\r\n"
                                "DTEND:20250102T110000Z\r\n"
                                "SUMMARY:Hello \r\n"
                                " World\r\n"
                                "DESCRIPTION:Line1\\nLine2\\, with\\; semicolon\\\\slash\r\n"
                                "LOCATION:Room \\, 1\r\n"
                                "END:VEVENT\r\n"_s);

    const auto events = parseICalEvents(ics, localMidnight(QDate(2025, 1, 1)), localMidnight(QDate(2025, 1, 10)));
    QCOMPARE(events.size(), 1);
    QCOMPARE(events.first().summary, u"Hello World"_s);
    QCOMPARE(events.first().description, u"Line1\nLine2, with; semicolon\\slash"_s);
    QCOMPARE(events.first().location, u"Room , 1"_s);
    QCOMPARE(events.first().uid, u"unfold-1"_s);
}

void TestAgenda::testDateTypes() {
    const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                "UID:utc-event\r\n"
                                "DTSTART:20250102T100000Z\r\n"
                                "DTEND:20250102T110000Z\r\n"
                                "SUMMARY:UTC event\r\n"
                                "END:VEVENT\r\n"
                                "BEGIN:VEVENT\r\n"
                                "UID:tzid-event\r\n"
                                "DTSTART;TZID=America/New_York:20250103T090000\r\n"
                                "DTEND;TZID=America/New_York:20250103T100000\r\n"
                                "SUMMARY:TZID event\r\n"
                                "END:VEVENT\r\n"
                                "BEGIN:VEVENT\r\n"
                                "UID:floating-event\r\n"
                                "DTSTART:20250104T120000\r\n"
                                "DURATION:PT30M\r\n"
                                "SUMMARY:Floating event\r\n"
                                "END:VEVENT\r\n"
                                "BEGIN:VEVENT\r\n"
                                "UID:all-day-single\r\n"
                                "DTSTART;VALUE=DATE:20250105\r\n"
                                "DTEND;VALUE=DATE:20250106\r\n"
                                "SUMMARY:Single all day\r\n"
                                "END:VEVENT\r\n"
                                "BEGIN:VEVENT\r\n"
                                "UID:all-day-multi\r\n"
                                "DTSTART;VALUE=DATE:20250107\r\n"
                                "DTEND;VALUE=DATE:20250109\r\n"
                                "SUMMARY:Multi all day\r\n"
                                "END:VEVENT\r\n"_s);

    const auto events = parseICalEvents(ics, localMidnight(QDate(2025, 1, 1)), localMidnight(QDate(2025, 1, 10)));

    AgendaEvent utcEvent;
    AgendaEvent tzidEvent;
    AgendaEvent floatingEvent;
    QList<AgendaEvent> singleAllDay;
    QList<AgendaEvent> multiAllDay;
    for (const auto& event : events) {
        if (event.uid == u"utc-event"_s)
            utcEvent = event;
        else if (event.uid == u"tzid-event"_s)
            tzidEvent = event;
        else if (event.uid == u"floating-event"_s)
            floatingEvent = event;
        else if (event.uid == u"all-day-single"_s)
            singleAllDay.append(event);
        else if (event.uid == u"all-day-multi"_s)
            multiAllDay.append(event);
    }

    QVERIFY(utcEvent.start.isValid());
    QCOMPARE(utcEvent.start.toUTC(), QDateTime(QDate(2025, 1, 2), QTime(10, 0), QTimeZone::UTC));
    QVERIFY(!utcEvent.allDay);
    QCOMPARE(utcEvent.displayDate, QDate(2025, 1, 2));

    QVERIFY(tzidEvent.start.isValid());
    QCOMPARE(tzidEvent.start.toUTC(), QDateTime(QDate(2025, 1, 3), QTime(14, 0), QTimeZone::UTC));
    QCOMPARE(tzidEvent.end.toUTC(), QDateTime(QDate(2025, 1, 3), QTime(15, 0), QTimeZone::UTC));

    QVERIFY(floatingEvent.start.isValid());
    QCOMPARE(floatingEvent.start.timeZone(), QTimeZone::systemTimeZone());
    QCOMPARE(floatingEvent.start.date(), QDate(2025, 1, 4));
    QCOMPARE(floatingEvent.start.time(), QTime(12, 0));
    QCOMPARE(floatingEvent.end, floatingEvent.start.addSecs(30 * 60));

    QCOMPARE(singleAllDay.size(), 1);
    QVERIFY(singleAllDay.first().allDay);
    QCOMPARE(singleAllDay.first().displayDate, QDate(2025, 1, 5));
    QCOMPARE(singleAllDay.first().endDate, QDate(2025, 1, 5));

    QCOMPARE(multiAllDay.size(), 2);
    QVERIFY(multiAllDay.at(0).allDay);
    QVERIFY(multiAllDay.at(1).allDay);
    QCOMPARE(multiAllDay.at(0).displayDate, QDate(2025, 1, 7));
    QCOMPARE(multiAllDay.at(1).displayDate, QDate(2025, 1, 8));
    QCOMPARE(multiAllDay.at(0).endDate, QDate(2025, 1, 8));
    QCOMPARE(multiAllDay.at(1).endDate, QDate(2025, 1, 8));
    QVERIFY(multiAllDay.at(0).id != multiAllDay.at(1).id);
}

void TestAgenda::testRecurrence() {
    const QDateTime rangeStart = localMidnight(QDate(2025, 1, 1));
    const QDateTime rangeEnd = localMidnight(QDate(2025, 3, 1));

    {
        const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                    "UID:daily-count\r\n"
                                    "DTSTART:20250101T090000Z\r\n"
                                    "DTEND:20250101T100000Z\r\n"
                                    "RRULE:FREQ=DAILY;COUNT=3\r\n"
                                    "SUMMARY:Daily\r\n"
                                    "END:VEVENT\r\n"_s);
        const auto events = parseICalEvents(ics, rangeStart, rangeEnd);
        QCOMPARE(eventDates(events), QList<QDate>({ QDate(2025, 1, 1), QDate(2025, 1, 2), QDate(2025, 1, 3) }));
    }

    {
        const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                    "UID:weekly-byday\r\n"
                                    "DTSTART:20250101T090000Z\r\n"
                                    "DTEND:20250101T100000Z\r\n"
                                    "RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT=4\r\n"
                                    "SUMMARY:Weekly\r\n"
                                    "END:VEVENT\r\n"_s);
        const auto events = parseICalEvents(ics, rangeStart, rangeEnd);
        QCOMPARE(eventDates(events),
            QList<QDate>({ QDate(2025, 1, 1), QDate(2025, 1, 3), QDate(2025, 1, 6), QDate(2025, 1, 8) }));
    }

    {
        const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                    "UID:monthly-byday\r\n"
                                    "DTSTART:20250115T090000Z\r\n"
                                    "DTEND:20250115T100000Z\r\n"
                                    "RRULE:FREQ=MONTHLY;BYMONTHDAY=15;COUNT=2\r\n"
                                    "SUMMARY:Monthly\r\n"
                                    "END:VEVENT\r\n"_s);
        const auto events = parseICalEvents(ics, rangeStart, rangeEnd);
        QCOMPARE(eventDates(events), QList<QDate>({ QDate(2025, 1, 15), QDate(2025, 2, 15) }));
    }

    {
        const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                    "UID:monthly-byday-ordinal\r\n"
                                    "DTSTART:20250113T090000Z\r\n"
                                    "DTEND:20250113T100000Z\r\n"
                                    "RRULE:FREQ=MONTHLY;BYDAY=2MO;COUNT=2\r\n"
                                    "SUMMARY:Second Monday\r\n"
                                    "END:VEVENT\r\n"_s);
        const auto events = parseICalEvents(ics, rangeStart, rangeEnd);
        QCOMPARE(eventDates(events), QList<QDate>({ QDate(2025, 1, 13), QDate(2025, 2, 10) }));
    }

    {
        const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                    "UID:yearly\r\n"
                                    "DTSTART:20250110T090000Z\r\n"
                                    "DTEND:20250110T100000Z\r\n"
                                    "RRULE:FREQ=YEARLY;COUNT=2\r\n"
                                    "SUMMARY:Yearly\r\n"
                                    "END:VEVENT\r\n"_s);
        const auto events = parseICalEvents(ics, rangeStart, localMidnight(QDate(2027, 1, 1)));
        QCOMPARE(eventDates(events), QList<QDate>({ QDate(2025, 1, 10), QDate(2026, 1, 10) }));
    }

    {
        const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                    "UID:until\r\n"
                                    "DTSTART:20250101T090000Z\r\n"
                                    "DTEND:20250101T100000Z\r\n"
                                    "RRULE:FREQ=DAILY;UNTIL=20250103T235959Z\r\n"
                                    "SUMMARY:Until\r\n"
                                    "END:VEVENT\r\n"_s);
        const auto events = parseICalEvents(ics, rangeStart, rangeEnd);
        QCOMPARE(eventDates(events), QList<QDate>({ QDate(2025, 1, 1), QDate(2025, 1, 2), QDate(2025, 1, 3) }));
    }

    {
        const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                    "UID:exdate\r\n"
                                    "DTSTART:20250101T090000Z\r\n"
                                    "DTEND:20250101T100000Z\r\n"
                                    "RRULE:FREQ=DAILY;COUNT=3\r\n"
                                    "EXDATE:20250102T090000Z\r\n"
                                    "SUMMARY:Exdate\r\n"
                                    "END:VEVENT\r\n"_s);
        const auto events = parseICalEvents(ics, rangeStart, rangeEnd);
        QCOMPARE(eventDates(events), QList<QDate>({ QDate(2025, 1, 1), QDate(2025, 1, 3) }));
    }

    {
        const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                    "UID:override\r\n"
                                    "DTSTART:20250101T090000Z\r\n"
                                    "DTEND:20250101T100000Z\r\n"
                                    "RRULE:FREQ=DAILY;COUNT=2\r\n"
                                    "SUMMARY:Original\r\n"
                                    "END:VEVENT\r\n"
                                    "BEGIN:VEVENT\r\n"
                                    "UID:override\r\n"
                                    "RECURRENCE-ID:20250102T090000Z\r\n"
                                    "DTSTART:20250102T110000Z\r\n"
                                    "DTEND:20250102T120000Z\r\n"
                                    "SUMMARY:Moved\r\n"
                                    "END:VEVENT\r\n"_s);
        const auto events = parseICalEvents(ics, rangeStart, rangeEnd);
        QCOMPARE(events.size(), 2);
        QCOMPARE(events.at(0).displayDate, QDate(2025, 1, 1));
        QCOMPARE(events.at(0).summary, u"Original"_s);
        QCOMPARE(events.at(1).displayDate, QDate(2025, 1, 2));
        QCOMPARE(events.at(1).summary, u"Moved"_s);
        QCOMPARE(events.at(1).start.toUTC().time(), QTime(11, 0));
    }

    {
        const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                    "UID:cancelled\r\n"
                                    "DTSTART:20250102T090000Z\r\n"
                                    "DTEND:20250102T100000Z\r\n"
                                    "STATUS:CANCELLED\r\n"
                                    "SUMMARY:Cancelled\r\n"
                                    "END:VEVENT\r\n"_s);
        QCOMPARE(parseICalEvents(ics, rangeStart, rangeEnd).size(), 0);
    }
}

void TestAgenda::testWeeklyImpossibleRule() {
    const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                "UID:impossible-weekly\r\n"
                                "DTSTART:20250101T090000Z\r\n"
                                "DTEND:20250101T100000Z\r\n"
                                "RRULE:FREQ=WEEKLY;BYMONTH=2;BYMONTHDAY=31\r\n"
                                "SUMMARY:Never happens\r\n"
                                "END:VEVENT\r\n"_s);
    QElapsedTimer timer;
    timer.start();
    const auto events = parseICalEvents(ics, localMidnight(QDate(2025, 1, 1)), localMidnight(QDate(2025, 3, 1)));
    QVERIFY(events.isEmpty());
    QVERIFY2(timer.elapsed() < 2000, qPrintable(QStringLiteral("elapsed %1 ms").arg(timer.elapsed())));
}

void TestAgenda::testByDayExtremeOrdinal() {
    const QString ics = makeIcs(u"BEGIN:VEVENT\r\n"
                                "UID:extreme-ordinal\r\n"
                                "DTSTART:20250115T090000Z\r\n"
                                "DTEND:20250115T100000Z\r\n"
                                "RRULE:FREQ=MONTHLY;BYDAY=999999999MO;COUNT=2\r\n"
                                "SUMMARY:Extreme ordinal\r\n"
                                "END:VEVENT\r\n"_s);
    const auto events = parseICalEvents(ics, localMidnight(QDate(2025, 1, 1)), localMidnight(QDate(2025, 4, 1)));
    QVERIFY(events.size() <= 2);
    for (const auto& event : events) {
        QVERIFY(event.displayDate.isValid());
        QVERIFY(event.start.isValid());
    }
}

void TestAgenda::testVTodoAndMarkCompleted() {
    const QString ics = makeIcs(u"BEGIN:VTODO\r\n"
                                "UID:todo-1\r\n"
                                "SUMMARY:High priority\r\n"
                                "DUE;VALUE=DATE:20250105\r\n"
                                "PRIORITY:1\r\n"
                                "CATEGORIES:Work,Urgent\r\n"
                                "URL:https://example.com/task/1\r\n"
                                "STATUS:NEEDS-ACTION\r\n"
                                "END:VTODO\r\n"
                                "BEGIN:VTODO\r\n"
                                "UID:todo-2\r\n"
                                "SUMMARY:Medium priority\r\n"
                                "DUE:20250106T100000Z\r\n"
                                "PRIORITY:5\r\n"
                                "END:VTODO\r\n"
                                "BEGIN:VTODO\r\n"
                                "UID:todo-3\r\n"
                                "SUMMARY:Low priority\r\n"
                                "PRIORITY:6\r\n"
                                "END:VTODO\r\n"
                                "BEGIN:VTODO\r\n"
                                "UID:todo-4\r\n"
                                "SUMMARY:No priority\r\n"
                                "PRIORITY:0\r\n"
                                "END:VTODO\r\n"
                                "BEGIN:VTODO\r\n"
                                "UID:todo-done\r\n"
                                "SUMMARY:Already done\r\n"
                                "STATUS:COMPLETED\r\n"
                                "END:VTODO\r\n"_s);

    const auto tasks = parseICalTasks(ics);
    QCOMPARE(tasks.size(), 4);

    QHash<QString, AgendaTask> byUid;
    for (const auto& task : tasks)
        byUid.insert(task.remoteId, task);

    QCOMPARE(byUid.value(u"todo-1"_s).priority, 4);
    QCOMPARE(byUid.value(u"todo-1"_s).content, u"High priority"_s);
    QCOMPARE(byUid.value(u"todo-1"_s).dueDate, u"2025-01-05"_s);
    QCOMPARE(byUid.value(u"todo-1"_s).labels, QStringList({ u"Work"_s, u"Urgent"_s }));
    QCOMPARE(byUid.value(u"todo-1"_s).url, u"https://example.com/task/1"_s);

    QCOMPARE(byUid.value(u"todo-2"_s).priority, 3);
    QVERIFY(!byUid.value(u"todo-2"_s).dueDate.isEmpty());
    QCOMPARE(byUid.value(u"todo-3"_s).priority, 2);
    QCOMPARE(byUid.value(u"todo-4"_s).priority, 1);
    QVERIFY(!byUid.contains(u"todo-done"_s));

    const QString completed = markVTodoCompleted(ics, QDateTime(QDate(2025, 1, 10), QTime(12, 0), QTimeZone::UTC));
    QVERIFY(completed.contains(u"STATUS:COMPLETED"_s));
    QVERIFY(completed.contains(u"COMPLETED:20250110T120000Z"_s));
    QVERIFY(completed.contains(u"PERCENT-COMPLETE:100"_s));
    QVERIFY(completed.contains(u"DTSTAMP:20250110T120000Z"_s));

    const auto after = parseICalTasks(completed);
    QCOMPARE(after.size(), 3);
    for (const auto& task : after)
        QVERIFY(task.remoteId != u"todo-1"_s);
}

void TestAgenda::testMarkVTodoCompletedUidAndFolding() {
    const QString ics = makeIcs(u"BEGIN:VTODO\r\n"
                                "UID:first\r\n"
                                "SUMMARY:First task\r\n"
                                "STATUS:NEEDS-ACTION\r\n"
                                "END:VTODO\r\n"
                                "BEGIN:VTODO\r\n"
                                "UID:second\r\n"
                                "SUMMARY:Second task\r\n"
                                "STATUS:NEEDS-ACTION\r\n"
                                " folded continuation of status\r\n"
                                "COMPLETED:20240101T000000Z\r\n"
                                "DTSTAMP:20240101T000000Z\r\n"
                                "PERCENT-COMPLETE:0\r\n"
                                "END:VTODO\r\n"_s);
    const QDateTime now(QDate(2025, 1, 10), QTime(12, 0), QTimeZone::UTC);
    const QString completed = markVTodoCompleted(ics, now, u"second"_s);

    const qsizetype firstPos = completed.indexOf(u"UID:first"_s);
    const qsizetype secondPos = completed.indexOf(u"UID:second"_s);
    QVERIFY(firstPos >= 0);
    QVERIFY(secondPos > firstPos);

    const QString firstBlock = completed.mid(firstPos, secondPos - firstPos);
    QVERIFY(firstBlock.contains(u"STATUS:NEEDS-ACTION"_s));
    QVERIFY(!firstBlock.contains(u"STATUS:COMPLETED"_s));
    QVERIFY(!firstBlock.contains(u"COMPLETED:"_s));

    const QString secondBlock = completed.mid(secondPos);
    QVERIFY(secondBlock.contains(u"STATUS:COMPLETED"_s));
    QVERIFY(secondBlock.contains(u"COMPLETED:20250110T120000Z"_s));
    QVERIFY(secondBlock.contains(u"PERCENT-COMPLETE:100"_s));
    QVERIFY(secondBlock.contains(u"DTSTAMP:20250110T120000Z"_s));
    QVERIFY(!secondBlock.contains(u"STATUS:NEEDS-ACTION"_s));
    QVERIFY(!secondBlock.contains(u"folded continuation"_s));
    QVERIFY(!secondBlock.contains(u"COMPLETED:20240101T000000Z"_s));
    QVERIFY(!secondBlock.contains(u"DTSTAMP:20240101T000000Z"_s));
    QVERIFY(!secondBlock.contains(u"PERCENT-COMPLETE:0"_s));
}

void TestAgenda::testMarkVTodoCompletedFoldedUid() {
    const QString uid = u"folded-uid-0123456789-abcdefghijklmnopqrstuvwxyz-0123456789-abcdefghijklmnopqrstuvwxyz"_s;
    QVERIFY(uid.size() > 75);
    const QString foldedUid = u"UID:"_s + uid.left(40) + u"\r\n\t"_s + uid.mid(40, 30) + u"\r\n "_s + uid.mid(70);
    const QString ics = makeIcs(u"BEGIN:VTODO\r\n"_s + foldedUid + u"\r\n"_s +
                                u"SUMMARY:Folded UID task\r\n"
                                "STATUS:NEEDS-ACTION\r\n"
                                "END:VTODO\r\n"
                                "BEGIN:VTODO\r\n"
                                "UID:other\r\n"
                                "SUMMARY:Other task\r\n"
                                "STATUS:NEEDS-ACTION\r\n"
                                "END:VTODO\r\n"_s);

    const auto before = parseICalTasks(ics);
    QCOMPARE(before.size(), 2);
    QCOMPARE(before.at(0).remoteId, uid);

    const QDateTime now(QDate(2025, 1, 10), QTime(12, 0), QTimeZone::UTC);
    const QString completed = markVTodoCompleted(ics, now, uid);
    QVERIFY(completed.contains(u"STATUS:COMPLETED"_s));
    QVERIFY(completed.contains(u"COMPLETED:20250110T120000Z"_s));

    const auto after = parseICalTasks(completed);
    QCOMPARE(after.size(), 1);
    QCOMPARE(after.first().remoteId, u"other"_s);
}

void TestAgenda::testTodoTxt() {
    const QString content = u"(A) Write report +Work @urgent due:2025-01-05\n"
                            "(B) Call mom @phone\n"
                            "(C) Low prio +Home\n"
                            "(D) Lowest +Home due:2025-01-02\n"
                            "x 2025-01-01 Completed task +Work\n"_s;

    const QDate today(2025, 1, 6);
    const auto tasks = parseTodoTxt(content, today);
    QCOMPARE(tasks.size(), 4);

    QCOMPARE(tasks.at(0).content, u"Write report"_s);
    QCOMPARE(tasks.at(0).project, u"Work"_s);
    QCOMPARE(tasks.at(0).labels, QStringList({ u"urgent"_s }));
    QCOMPARE(tasks.at(0).dueDate, u"2025-01-05"_s);
    QCOMPARE(tasks.at(0).priority, 4);
    QVERIFY(tasks.at(0).overdue);
    QCOMPARE(tasks.at(0).lineIndex, 0);

    QCOMPARE(tasks.at(1).content, u"Call mom"_s);
    QCOMPARE(tasks.at(1).labels, QStringList({ u"phone"_s }));
    QCOMPARE(tasks.at(1).priority, 3);
    QCOMPARE(tasks.at(2).priority, 2);
    QCOMPARE(tasks.at(3).priority, 1);
    QVERIFY(tasks.at(3).overdue);

    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const QString filePath = dir.filePath(u"todo.txt"_s);
    {
        QFile file(filePath);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(content.toUtf8());
    }

    QString error;
    QCOMPARE(tasks.at(0).rawLine, u"(A) Write report +Work @urgent due:2025-01-05"_s);
    QVERIFY2(completeTodoTxtFile(filePath, 0, tasks.at(0).rawLine, today, &error), qPrintable(error));
    QFile file(filePath);
    QVERIFY(file.open(QIODevice::ReadOnly));
    const QString afterComplete = QString::fromUtf8(file.readAll());
    file.close();
    QVERIFY(afterComplete.startsWith(u"x 2025-01-06 (A) Write report +Work @urgent due:2025-01-05\n"_s));
    QCOMPARE(parseTodoTxt(afterComplete, today).size(), 3);

    QVERIFY2(addTodoTxtTask(filePath, u"New task"_s, QDate(2025, 1, 10), u"Work"_s, 4, &error), qPrintable(error));
    QVERIFY(file.open(QIODevice::ReadOnly));
    const QString afterAdd = QString::fromUtf8(file.readAll());
    file.close();
    QVERIFY(afterAdd.contains(u"(A) New task due:2025-01-10 +Work\n"_s));
    const auto reparsed = parseTodoTxt(afterAdd, today);
    QCOMPARE(reparsed.size(), 4);
    QCOMPARE(reparsed.last().content, u"New task"_s);
    QCOMPARE(reparsed.last().project, u"Work"_s);
    QCOMPARE(reparsed.last().dueDate, u"2025-01-10"_s);
    QCOMPARE(reparsed.last().priority, 4);
}

void TestAgenda::testTodoTxtRawLineCompletion() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const QString filePath = dir.filePath(u"todo.txt"_s);
    const QString original = u"(A) First task\n(B) Second task\n"_s;
    {
        QFile file(filePath);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(original.toUtf8());
    }

    const QDate today(2025, 1, 6);
    const auto parsed = parseTodoTxt(original, today);
    QCOMPARE(parsed.size(), 2);
    QCOMPARE(parsed.at(1).rawLine, u"(B) Second task"_s);

    // External edit shifts the line down by one.
    {
        QFile file(filePath);
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
        file.write((u"New external line\n"_s + original).toUtf8());
    }

    QString error;
    QVERIFY2(
        completeTodoTxtFile(filePath, parsed.at(1).lineIndex, parsed.at(1).rawLine, today, &error), qPrintable(error));
    QFile file(filePath);
    QVERIFY(file.open(QIODevice::ReadOnly));
    const QString completed = QString::fromUtf8(file.readAll());
    file.close();
    QCOMPARE(completed, u"New external line\n(A) First task\nx 2025-01-06 (B) Second task\n"_s);

    QVERIFY(!completeTodoTxtFile(filePath, 0, u"(Z) Missing task"_s, today, &error));
    QVERIFY(!error.isEmpty());
    QVERIFY(file.open(QIODevice::ReadOnly));
    const QString unchanged = QString::fromUtf8(file.readAll());
    file.close();
    QCOMPARE(unchanged, completed);
}

void TestAgenda::testProviders() {
    const QString xml =
        u"<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
        "<D:multistatus xmlns:D=\"DAV:\" xmlns:C=\"urn:ietf:params:xml:ns:caldav\">\n"
        "  <D:response>\n"
        "    <D:href>/caldav/cal/event1.ics</D:href>\n"
        "    <D:propstat>\n"
        "      <D:prop>\n"
        "        <D:getetag>\"etag-1\"</D:getetag>\n"
        "        "
        "<C:calendar-data>BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:1\r\nEND:VEVENT\r\nEND:VCALENDAR</C:calendar-data>\n"
        "      </D:prop>\n"
        "      <D:status>HTTP/1.1 200 OK</D:status>\n"
        "    </D:propstat>\n"
        "  </D:response>\n"
        "  <D:response>\n"
        "    <D:href>/caldav/cal/event2.ics</D:href>\n"
        "    <D:propstat>\n"
        "      <D:prop>\n"
        "        <D:getetag>\"etag-2\"</D:getetag>\n"
        "        <C:calendar-data>BEGIN:VCALENDAR\r\nEND:VCALENDAR</C:calendar-data>\n"
        "      </D:prop>\n"
        "    </D:propstat>\n"
        "  </D:response>\n"
        "</D:multistatus>\n"_s;

    const auto items = parseCalDavMultiStatus(xml);
    QCOMPARE(items.size(), 2);
    QCOMPARE(items.at(0).href, u"/caldav/cal/event1.ics"_s);
    QCOMPARE(items.at(0).etag, u"\"etag-1\""_s);
    QVERIFY(items.at(0).calendarData.contains(u"UID:1"_s));
    QCOMPARE(items.at(1).href, u"/caldav/cal/event2.ics"_s);
    QCOMPARE(items.at(1).etag, u"\"etag-2\""_s);

    const auto todoistProjectsDoc =
        QJsonDocument::fromJson(u"[{\"id\":\"p1\",\"name\":\"Work\"},{\"id\":\"p2\",\"name\":\"Private\"}]"_s.toUtf8());
    const auto todoistProjects = parseTodoistProjects(todoistProjectsDoc.array());
    QCOMPARE(todoistProjects.value(u"p1"_s), u"Work"_s);
    QCOMPARE(todoistProjects.value(u"p2"_s), u"Private"_s);

    const auto todoistTasksDoc =
        QJsonDocument::fromJson(u"[\n"
                                "  {\"id\":\"t1\",\"content\":\"Finish report\",\"project_id\":\"p1\",\"priority\":4,"
                                "\"labels\":[\"urgent\"],\"due\":{\"date\":\"2025-01-05\"}},\n"
                                "  {\"id\":\"t2\",\"content\":\"Buy milk\",\"project_id\":\"p2\",\"priority\":1,"
                                "\"due\":{\"datetime\":\"2025-01-04T10:00:00Z\"}},\n"
                                "  {\"id\":\"t3\",\"content\":\"Done task\",\"project_id\":\"p1\",\"checked\":true}\n"
                                "]"_s.toUtf8());
    const auto todoistTasks =
        parseTodoistTasks(todoistTasksDoc.array(), todoistProjects, QStringList({ u"private"_s }), QDate(2025, 1, 6));
    QCOMPARE(todoistTasks.size(), 2);
    QCOMPARE(todoistTasks.at(0).content, u"Finish report"_s);
    QCOMPARE(todoistTasks.at(0).project, u"Work"_s);
    QCOMPARE(todoistTasks.at(0).priority, 4);
    QCOMPARE(todoistTasks.at(0).dueDate, u"2025-01-05"_s);
    QCOMPARE(todoistTasks.at(0).labels, QStringList({ u"urgent"_s }));
    QVERIFY(todoistTasks.at(0).overdue);
    QVERIFY(!todoistTasks.at(0).readOnly);
    QCOMPARE(todoistTasks.at(1).project, u"Private"_s);
    QVERIFY(todoistTasks.at(1).readOnly);

    const auto vikunjaProjectsDoc =
        QJsonDocument::fromJson(u"[{\"id\":1,\"title\":\"Home\"},{\"id\":2,\"title\":\"Locked\"}]"_s.toUtf8());
    const auto vikunjaProjects = parseVikunjaProjects(vikunjaProjectsDoc.array());
    QCOMPARE(vikunjaProjects.value(u"1"_s), u"Home"_s);
    QCOMPARE(vikunjaProjects.value(u"2"_s), u"Locked"_s);

    const auto vikunjaTasksDoc = QJsonDocument::fromJson(
        u"[\n"
        "  {\"id\":10,\"title\":\"Clean kitchen\",\"project_id\":1,\"done\":false,\"priority\":3,"
        "\"due_date\":\"2025-01-04T10:30:00Z\",\"labels\":[{\"title\":\"home\"}]},\n"
        "  {\"id\":11,\"title\":\"Locked task\",\"project_id\":2,\"done\":false,\"priority\":0},\n"
        "  {\"id\":12,\"title\":\"Already done\",\"project_id\":1,\"done\":true}\n"
        "]"_s.toUtf8());
    const auto vikunjaTasks =
        parseVikunjaTasks(vikunjaTasksDoc.array(), vikunjaProjects, QStringList({ u"locked"_s }), QDate(2025, 1, 6));
    QCOMPARE(vikunjaTasks.size(), 2);
    QCOMPARE(vikunjaTasks.at(0).content, u"Clean kitchen"_s);
    QCOMPARE(vikunjaTasks.at(0).project, u"Home"_s);
    QCOMPARE(vikunjaTasks.at(0).priority, 4);
    QCOMPARE(vikunjaTasks.at(0).labels, QStringList({ u"home"_s }));
    QCOMPARE(vikunjaTasks.at(0).dueDate, u"2025-01-04"_s);
    QVERIFY(vikunjaTasks.at(0).overdue);
    QVERIFY(vikunjaTasks.at(1).readOnly);

    const auto tickTickDoc = QJsonDocument::fromJson(
        u"{\"tasks\":[\n"
        "  {\"id\":\"tt1\",\"title\":\"Pay bills\",\"status\":0,\"priority\":5,\"isAllDay\":true,"
        "\"dueDate\":\"2025-01-05T00:00:00.000+0000\"},\n"
        "  {\"id\":\"tt2\",\"title\":\"Call bank\",\"status\":0,\"priority\":3,"
        "\"dueDate\":\"2025-01-04T09:00:00.000+0000\"},\n"
        "  {\"id\":\"tt3\",\"title\":\"Completed\",\"status\":2}\n"
        "]}"_s.toUtf8());
    const auto tickTickTasks =
        parseTickTickTasks(tickTickDoc.object(), u"Work"_s, QStringList({ u"work"_s }), QDate(2025, 1, 6));
    QCOMPARE(tickTickTasks.size(), 2);
    QCOMPARE(tickTickTasks.at(0).content, u"Pay bills"_s);
    QCOMPARE(tickTickTasks.at(0).priority, 4);
    QCOMPARE(tickTickTasks.at(0).project, u"Work"_s);
    QVERIFY(tickTickTasks.at(0).readOnly);
    QVERIFY(tickTickTasks.at(0).dueTime.isEmpty());
    QCOMPARE(tickTickTasks.at(1).priority, 3);
    QVERIFY(!tickTickTasks.at(1).dueTime.isEmpty());
}

void TestAgenda::testUrlOriginHelpers() {
    QVERIFY(isValidHttpUrl(QUrl(u"https://example.com/caldav"_s)));
    QVERIFY(isValidHttpUrl(QUrl(u"http://example.com:8080/x"_s)));
    QVERIFY(!isValidHttpUrl(QUrl(u"file:///tmp/cal.ics"_s)));
    QVERIFY(!isValidHttpUrl(QUrl(u"ftp://example.com/x"_s)));
    QVERIFY(!isValidHttpUrl(QUrl(u"https:///missing-host"_s)));

    QVERIFY(isSameOrigin(QUrl(u"https://example.com/a"_s), QUrl(u"https://EXAMPLE.COM:443/b"_s)));
    QVERIFY(isSameOrigin(QUrl(u"http://example.com/a"_s), QUrl(u"http://example.com:80/b"_s)));
    QVERIFY(!isSameOrigin(QUrl(u"https://example.com/a"_s), QUrl(u"https://other.example.com/b"_s)));
    QVERIFY(!isSameOrigin(QUrl(u"https://example.com/a"_s), QUrl(u"http://example.com/b"_s)));
    QVERIFY(!isSameOrigin(QUrl(u"http://example.com/a"_s), QUrl(u"https://example.com/b"_s)));
    QVERIFY(!isSameOrigin(QUrl(u"https://example.com:443/a"_s), QUrl(u"https://example.com:8443/b"_s)));
    QVERIFY(!isSameOrigin(QUrl(u"https://example.com/a"_s), QUrl(u"file:///etc/passwd"_s)));
}

void TestAgenda::testVikunjaUndatedTask() {
    const auto doc = QJsonDocument::fromJson(u"[{\"id\":20,\"title\":\"Undated\",\"project_id\":1,\"done\":false,"
                                             "\"due_date\":\"0001-01-01T00:00:00Z\"}]"_s.toUtf8());
    const auto tasks = parseVikunjaTasks(doc.array(), { { u"1"_s, u"Home"_s } }, {}, QDate(2025, 1, 6));
    QCOMPARE(tasks.size(), 1);
    QVERIFY(tasks.at(0).dueDate.isEmpty());
    QVERIFY(!tasks.at(0).overdue);
}

void TestAgenda::testTickTickProjectId() {
    const auto doc = QJsonDocument::fromJson(
        u"{\"projectId\":\"top-level\",\"tasks\":[\n"
        "  {\"id\":\"tt1\",\"title\":\"Inbox task\",\"projectId\":\"inbox123456\",\"status\":0},\n"
        "  {\"id\":\"tt2\",\"title\":\"Fallback task\",\"status\":0}\n"
        "]}"_s.toUtf8());
    const auto tasks = parseTickTickTasks(doc.object(), u"Inbox"_s, {}, QDate(2025, 1, 6));
    QCOMPARE(tasks.size(), 2);
    QCOMPARE(tasks.at(0).projectId, u"inbox123456"_s);
    QCOMPARE(tasks.at(1).projectId, u"top-level"_s);
}

void TestAgenda::testSecretStore() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QByteArray oldDataHome = qgetenv("XDG_DATA_HOME");
    const QByteArray oldBackend = qgetenv("CAELESTIA_AGENDA_SECRET_BACKEND");
    qputenv("XDG_DATA_HOME", dir.path().toUtf8());
    qputenv("CAELESTIA_AGENDA_SECRET_BACKEND", "file");

    {
        SecretStore store(true);
        QCOMPARE(SecretStore::secretsFilePath(), dir.filePath(u"caelestia/agenda-secrets.json"_s));
        QVERIFY(store.isUsingFileBackend());
        QVERIFY(!store.has(u"alpha"_s));
        QVERIFY(store.set(u"alpha"_s, u"secret-value"_s));
        QVERIFY(store.has(u"alpha"_s));
        QCOMPARE(store.get(u"alpha"_s), u"secret-value"_s);
        QVERIFY(store.set(u"beta"_s, u"other"_s));

        const QFileInfo info(SecretStore::secretsFilePath());
        QVERIFY(info.exists());
        const auto perms = info.permissions();
        QVERIFY(perms.testFlag(QFileDevice::ReadOwner));
        QVERIFY(perms.testFlag(QFileDevice::WriteOwner));
        QVERIFY(!perms.testFlag(QFileDevice::ReadGroup));
        QVERIFY(!perms.testFlag(QFileDevice::WriteGroup));
        QVERIFY(!perms.testFlag(QFileDevice::ReadOther));
        QVERIFY(!perms.testFlag(QFileDevice::WriteOther));

        SecretStore second(true);
        QCOMPARE(second.get(u"beta"_s), u"other"_s);

        QVERIFY(store.remove(u"alpha"_s));
        QVERIFY(!store.has(u"alpha"_s));
        QVERIFY(store.get(u"alpha"_s).isEmpty());
        QCOMPARE(store.get(u"beta"_s), u"other"_s);
    }

    if (oldDataHome.isNull())
        qunsetenv("XDG_DATA_HOME");
    else
        qputenv("XDG_DATA_HOME", oldDataHome);
    if (oldBackend.isNull())
        qunsetenv("CAELESTIA_AGENDA_SECRET_BACKEND");
    else
        qputenv("CAELESTIA_AGENDA_SECRET_BACKEND", oldBackend);
}

void TestAgenda::testSecretStoreCorruptedJson() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QByteArray oldDataHome = qgetenv("XDG_DATA_HOME");
    const QByteArray oldBackend = qgetenv("CAELESTIA_AGENDA_SECRET_BACKEND");
    qputenv("XDG_DATA_HOME", dir.path().toUtf8());
    qputenv("CAELESTIA_AGENDA_SECRET_BACKEND", "file");

    const QString path = SecretStore::secretsFilePath();
    QVERIFY(QDir().mkpath(QFileInfo(path).absolutePath()));
    const QByteArray corrupted = "{not valid json";
    {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write(corrupted);
    }

    {
        SecretStore store(true);
        QVERIFY(!store.set(u"alpha"_s, u"secret"_s));
        QFile file(path);
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(file.readAll(), corrupted);
    }

    QVERIFY(QFile::remove(path));
    {
        SecretStore store(true);
        QVERIFY(store.set(u"alpha"_s, u"secret"_s));
        const auto filePerms = QFile::permissions(path);
        QVERIFY(filePerms.testFlag(QFileDevice::ReadOwner));
        QVERIFY(filePerms.testFlag(QFileDevice::WriteOwner));
        QVERIFY(filePerms.testFlag(QFileDevice::ReadUser));
        QVERIFY(filePerms.testFlag(QFileDevice::WriteUser));
        QVERIFY(!filePerms.testFlag(QFileDevice::ExeOwner));
        QVERIFY(!filePerms.testFlag(QFileDevice::ExeUser));
        QVERIFY(!filePerms.testFlag(QFileDevice::ReadGroup));
        QVERIFY(!filePerms.testFlag(QFileDevice::WriteGroup));
        QVERIFY(!filePerms.testFlag(QFileDevice::ExeGroup));
        QVERIFY(!filePerms.testFlag(QFileDevice::ReadOther));
        QVERIFY(!filePerms.testFlag(QFileDevice::WriteOther));
        QVERIFY(!filePerms.testFlag(QFileDevice::ExeOther));
        const QFileInfo dirInfo(QFileInfo(path).absolutePath());
        const auto dirPerms = dirInfo.permissions();
        QVERIFY(dirPerms.testFlag(QFileDevice::ReadOwner));
        QVERIFY(dirPerms.testFlag(QFileDevice::WriteOwner));
        QVERIFY(dirPerms.testFlag(QFileDevice::ExeOwner));
        QVERIFY(!dirPerms.testFlag(QFileDevice::ReadGroup));
        QVERIFY(!dirPerms.testFlag(QFileDevice::WriteGroup));
        QVERIFY(!dirPerms.testFlag(QFileDevice::ExeGroup));
        QVERIFY(!dirPerms.testFlag(QFileDevice::ReadOther));
        QVERIFY(!dirPerms.testFlag(QFileDevice::WriteOther));
        QVERIFY(!dirPerms.testFlag(QFileDevice::ExeOther));
    }

    if (oldDataHome.isNull())
        qunsetenv("XDG_DATA_HOME");
    else
        qputenv("XDG_DATA_HOME", oldDataHome);
    if (oldBackend.isNull())
        qunsetenv("CAELESTIA_AGENDA_SECRET_BACKEND");
    else
        qputenv("CAELESTIA_AGENDA_SECRET_BACKEND", oldBackend);
}

void TestAgenda::testSecretStoreRevisionGuard() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QByteArray oldDataHome = qgetenv("XDG_DATA_HOME");
    const QByteArray oldBackend = qgetenv("CAELESTIA_AGENDA_SECRET_BACKEND");
    qputenv("XDG_DATA_HOME", dir.path().toUtf8());
    qputenv("CAELESTIA_AGENDA_SECRET_BACKEND", "file");

    {
        SecretStore writer(true);
        QVERIFY(writer.set(u"alpha"_s, u"disk-old"_s));
        QVERIFY(writer.set(u"gamma"_s, u"disk-gamma"_s));
    }

    {
        SecretStore store(true);
        SecretStore worker = store;

        const quint64 alphaRevision = store.revision(u"alpha"_s);
        store.cacheValue(u"alpha"_s, u"gui-new"_s);
        QCOMPARE(store.revision(u"alpha"_s), alphaRevision + 1);
        QVERIFY(worker.resolveIfUnchanged(u"alpha"_s, alphaRevision));
        QCOMPARE(store.cached(u"alpha"_s), u"gui-new"_s);
        QVERIFY(store.hasCached(u"alpha"_s));

        const quint64 betaRevision = store.revision(u"beta"_s);
        store.cacheValue(u"beta"_s, u"gui-beta"_s);
        QVERIFY(!worker.resolveIfUnchanged(u"beta"_s, betaRevision));
        QCOMPARE(store.cached(u"beta"_s), u"gui-beta"_s);
        QVERIFY(store.hasCached(u"beta"_s));

        const quint64 gammaRevision = store.revision(u"gamma"_s);
        store.cacheMissing(u"gamma"_s);
        QVERIFY(worker.resolveIfUnchanged(u"gamma"_s, gammaRevision));
        QVERIFY(!store.hasCached(u"gamma"_s));
        QVERIFY(store.cached(u"gamma"_s).isEmpty());
        QVERIFY(store.isResolved(u"gamma"_s));
    }

    if (oldDataHome.isNull())
        qunsetenv("XDG_DATA_HOME");
    else
        qputenv("XDG_DATA_HOME", oldDataHome);
    if (oldBackend.isNull())
        qunsetenv("CAELESTIA_AGENDA_SECRET_BACKEND");
    else
        qputenv("CAELESTIA_AGENDA_SECRET_BACKEND", oldBackend);
}

void TestAgenda::testSecretStoreCorruptedFileNotCached() {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());

    const QByteArray oldDataHome = qgetenv("XDG_DATA_HOME");
    const QByteArray oldBackend = qgetenv("CAELESTIA_AGENDA_SECRET_BACKEND");
    qputenv("XDG_DATA_HOME", dir.path().toUtf8());
    qputenv("CAELESTIA_AGENDA_SECRET_BACKEND", "file");

    const QString path = SecretStore::secretsFilePath();
    QVERIFY(QDir().mkpath(QFileInfo(path).absolutePath()));
    {
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("{not valid json");
    }

    {
        SecretStore store(true);
        QVERIFY(!store.has(u"alpha"_s));
        QVERIFY(!store.isResolved(u"alpha"_s));
        QVERIFY(store.get(u"alpha"_s).isEmpty());
        QVERIFY(!store.isResolved(u"alpha"_s));

        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly | QIODevice::Truncate));
        file.write("{\"alpha\":\"recovered\"}");
        file.close();

        QCOMPARE(store.get(u"alpha"_s), u"recovered"_s);
        QVERIFY(store.isResolved(u"alpha"_s));
        QVERIFY(store.hasCached(u"alpha"_s));
    }

    if (oldDataHome.isNull())
        qunsetenv("XDG_DATA_HOME");
    else
        qputenv("XDG_DATA_HOME", oldDataHome);
    if (oldBackend.isNull())
        qunsetenv("CAELESTIA_AGENDA_SECRET_BACKEND");
    else
        qputenv("CAELESTIA_AGENDA_SECRET_BACKEND", oldBackend);
}

QTEST_GUILESS_MAIN(TestAgenda)

#include "tst_agenda.moc"
