#include "agendaservice.hpp"

#include <qdir.h>
#include <qdiriterator.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qjsonobject.h>
#include <qjsonparseerror.h>
#include <qjsonvalue.h>
#include <qloggingcategory.h>
#include <qmetaobject.h>
#include <qnetworkrequest.h>
#include <qsavefile.h>
#include <qtconcurrentrun.h>
#include <qthreadpool.h>
#include <qtimezone.h>
#include <qurl.h>
#include <qurlquery.h>

#include <algorithm>
#include <utility>

#include "config/rootnodes.hpp"
#include "icalparser.hpp"
#include "providers.hpp"
#include "todotxt.hpp"

namespace caelestia::shell::services::agenda {

using Qt::StringLiterals::operator""_s;

namespace {

Q_LOGGING_CATEGORY(lcAgenda, "caelestia.agenda", QtWarningMsg)

constexpr int k_transferTimeoutMs = 25000;
constexpr int k_maxPaginationPages = 50;
constexpr int k_maxVikunjaPages = 20;
constexpr int k_vikunjaPerPage = 50;
constexpr int k_configDebounceMs = 150;

QString normalizedSourceType(const QString& raw, const QString& fallback) {
    const QString type = raw.trimmed().toLower();
    return type.isEmpty() ? fallback : type;
}

bool calendarSourceEnabled(const config::AgendaCalendarSource* source) {
    if (!source || !source->enabled())
        return false;
    const QString type = normalizedSourceType(source->type(), u"ics"_s);
    return (type == u"ics"_s || type == u"caldav"_s) && !source->url().trimmed().isEmpty();
}

struct TaskSourceFlags {
    bool hasTasks = false;
    bool hasLocal = false;
};

TaskSourceFlags taskSourceFlags(const config::AgendaTaskSource* source) {
    TaskSourceFlags flags;
    if (!source || !source->enabled())
        return flags;
    const QString type = normalizedSourceType(source->type(), u"local"_s);
    if (type == u"local"_s) {
        flags.hasTasks = true;
        flags.hasLocal = true;
        return flags;
    }
    flags.hasTasks = type == u"todoist"_s || type == u"ticktick"_s ||
                     ((type == u"caldav"_s || type == u"vikunja"_s) && !source->url().trimmed().isEmpty());
    return flags;
}

QString cacheFilePath() {
    QString cacheHome = qEnvironmentVariable("XDG_CACHE_HOME");
    if (cacheHome.isEmpty())
        cacheHome = QDir::homePath() + u"/.cache"_s;
    return cacheHome + u"/caelestia/agenda-cache.json"_s;
}

QString localPathFromUrl(const QString& raw) {
    QString value = raw.trimmed();
    if (value.startsWith(u"file://"_s, Qt::CaseInsensitive))
        return QUrl(value).toLocalFile();
    if (value == u"~"_s)
        return QDir::homePath();
    if (value.startsWith(u"~/"_s))
        return QDir::homePath() + value.mid(1);
    return value;
}

bool isRemoteUrl(const QString& raw) {
    const QString value = raw.trimmed();
    return value.startsWith(u"http://"_s, Qt::CaseInsensitive) ||
           value.startsWith(u"https://"_s, Qt::CaseInsensitive) ||
           value.startsWith(u"webcal://"_s, Qt::CaseInsensitive);
}

QUrl normalizeRemoteUrl(const QString& raw) {
    QString value = raw.trimmed();
    if (value.startsWith(u"webcal://"_s, Qt::CaseInsensitive))
        value = u"https://"_s + value.mid(9);
    return { value };
}

QByteArray authHeaderFor(const QString& username, const QString& secret) {
    if (secret.isEmpty())
        return {};
    if (!username.isEmpty())
        return "Basic " + QStringLiteral("%1:%2").arg(username, secret).toUtf8().toBase64();
    return "Bearer " + secret.toUtf8();
}

QString describeReplyError(const QNetworkReply* reply, int status, QNetworkReply::NetworkError error) {
    if (status > 0)
        return QStringLiteral("HTTP %1").arg(status);

    switch (error) {
    case QNetworkReply::ConnectionRefusedError:
        return u"connection refused"_s;
    case QNetworkReply::RemoteHostClosedError:
        return u"connection closed"_s;
    case QNetworkReply::HostNotFoundError:
        return u"host not found"_s;
    case QNetworkReply::TimeoutError:
        return u"request timed out"_s;
    case QNetworkReply::OperationCanceledError:
        return u"request cancelled"_s;
    case QNetworkReply::SslHandshakeFailedError:
        return u"TLS handshake failed"_s;
    case QNetworkReply::TemporaryNetworkFailureError:
    case QNetworkReply::NetworkSessionFailedError:
        return u"network unavailable"_s;
    case QNetworkReply::ProxyConnectionRefusedError:
    case QNetworkReply::ProxyConnectionClosedError:
    case QNetworkReply::ProxyNotFoundError:
    case QNetworkReply::ProxyTimeoutError:
    case QNetworkReply::ProxyAuthenticationRequiredError:
    case QNetworkReply::UnknownProxyError:
        return u"proxy error"_s;
    case QNetworkReply::AuthenticationRequiredError:
        return u"authentication required"_s;
    case QNetworkReply::ContentAccessDenied:
        return u"access denied"_s;
    case QNetworkReply::ContentNotFoundError:
        return u"not found"_s;
    case QNetworkReply::TooManyRedirectsError:
    case QNetworkReply::InsecureRedirectError:
        return u"redirect error"_s;
    default:
        Q_UNUSED(reply)
        return u"network error"_s;
    }
}

QString sourceError(const QString& sourceName, const QString& detail) {
    return QStringLiteral("Source \"%1\": %2").arg(sourceName, detail);
}

QList<QVariantMap> toMapList(const QVariantList& list) {
    QList<QVariantMap> maps;
    maps.reserve(list.size());
    for (const auto& value : list)
        maps.append(value.toMap());
    return maps;
}

} // namespace

AgendaService::AgendaService(QObject* parent)
    : QObject(parent)
    , m_nam(new QNetworkAccessManager(this))
    , m_refreshTimer(new QTimer(this))
    , m_configDebounce(new QTimer(this))
    , m_secretPool(std::make_unique<QThreadPool>()) {
    m_secretPool->setMaxThreadCount(1);
    m_configDebounce->setSingleShot(true);
    m_configDebounce->setInterval(k_configDebounceMs);
    connect(m_configDebounce, &QTimer::timeout, this, &AgendaService::refreshAll);
    connect(m_refreshTimer, &QTimer::timeout, this, &AgendaService::refreshAll);

    connectConfig();
    loadCache();
    updateSourceFlags();
    updateTimer();
    rebuildFromCache();
    prefetchConfiguredSecrets();

    QTimer::singleShot(0, this, [this] {
        if (timerShouldRun())
            refreshAll();
    });
}

AgendaService::~AgendaService() = default;

QVariantList AgendaService::calendarEvents() const {
    return m_calendarEvents;
}

QVariantList AgendaService::calendarSections() const {
    return m_calendarSections;
}

QVariantList AgendaService::tasks() const {
    return m_tasks;
}

QVariantList AgendaService::taskSections() const {
    return m_taskSections;
}

QString AgendaService::selectedDate() const {
    return m_selectedDate;
}

bool AgendaService::dayMode() const {
    return !m_selectedDate.isEmpty();
}

bool AgendaService::loadingCalendar() const {
    return m_loadingCalendar;
}

bool AgendaService::loadingTasks() const {
    return m_loadingTasks;
}

bool AgendaService::calendarStale() const {
    return m_calendarStale;
}

bool AgendaService::tasksStale() const {
    return m_tasksStale;
}

QString AgendaService::calendarError() const {
    return m_calendarError;
}

QString AgendaService::tasksError() const {
    return m_tasksError;
}

bool AgendaService::hasCalendarSources() const {
    return m_hasCalendarSources;
}

bool AgendaService::hasTaskSources() const {
    return m_hasTaskSources;
}

bool AgendaService::hasLocalTaskSource() const {
    return m_hasLocalTaskSource;
}

bool AgendaService::showAgenda() {
    return config::ConfigSingleton::instance()->dashboard()->showAgenda();
}

bool AgendaService::showCalendar() const {
    return m_agendaCfg && m_agendaCfg->showCalendar();
}

bool AgendaService::showTasks() const {
    return m_agendaCfg && m_agendaCfg->showTasks();
}

int AgendaService::calendarDays() const {
    return m_agendaCfg ? qBound(1, m_agendaCfg->calendarDays(), 31) : 7;
}

int AgendaService::taskDays() const {
    return m_agendaCfg ? qBound(0, m_agendaCfg->taskDays(), 31) : 3;
}

bool AgendaService::timerShouldRun() const {
    if (!showAgenda())
        return false;
    const bool calendar = showCalendar() && m_hasCalendarSources;
    const bool tasks = showTasks() && m_hasTaskSources;
    return calendar || tasks;
}

void AgendaService::connectConfig() {
    const auto* const dashboard = config::ConfigSingleton::instance()->dashboard();
    m_agendaCfg = dashboard->agenda();

    connect(dashboard, &config::DashboardConfig::showAgendaChanged, this, &AgendaService::onConfigChanged);
    connect(m_agendaCfg, &config::AgendaConfig::showCalendarChanged, this, &AgendaService::onConfigChanged);
    connect(m_agendaCfg, &config::AgendaConfig::showTasksChanged, this, &AgendaService::onConfigChanged);
    connect(m_agendaCfg, &config::AgendaConfig::calendarDaysChanged, this, &AgendaService::onConfigChanged);
    connect(m_agendaCfg, &config::AgendaConfig::taskDaysChanged, this, &AgendaService::onConfigChanged);
    connect(m_agendaCfg, &config::AgendaConfig::refreshIntervalChanged, this, &AgendaService::onConfigChanged);

    const auto* const calendarSources = m_agendaCfg->calendarSources();
    connect(calendarSources, &config::AgendaCalendarSourceList::elementsChanged, this,
        [this](const QList<qsizetype>&, const QList<qsizetype>&, const QList<QPair<qsizetype, qsizetype>>&) {
            onSourcesChanged();
        });

    const auto* const taskSources = m_agendaCfg->taskSources();
    connect(taskSources, &config::AgendaTaskSourceList::elementsChanged, this,
        [this](const QList<qsizetype>&, const QList<qsizetype>&, const QList<QPair<qsizetype, qsizetype>>&) {
            onSourcesChanged();
        });

    reconnectSourceSignals();
}

void AgendaService::reconnectSourceSignals() {
    for (const auto& connection : std::as_const(m_sourceConnections))
        disconnect(connection);
    m_sourceConnections.clear();

    if (!m_agendaCfg)
        return;

    const auto* const calendarSources = m_agendaCfg->calendarSources();
    for (qsizetype i = 0; i < calendarSources->count(); ++i) {
        const auto* const source = calendarSources->at(i);
        if (!source)
            continue;
        m_sourceConnections.append(connect(source, &settings::Node::optionChanged, this, [this](const QString&) {
            onSourcesChanged();
        }));
    }

    const auto* const taskSources = m_agendaCfg->taskSources();
    for (qsizetype i = 0; i < taskSources->count(); ++i) {
        const auto* const source = taskSources->at(i);
        if (!source)
            continue;
        m_sourceConnections.append(connect(source, &settings::Node::optionChanged, this, [this](const QString&) {
            onSourcesChanged();
        }));
    }
}

void AgendaService::onConfigChanged() {
    updateSourceFlags();
    updateTimer();
    rebuildPublicCalendar();
    rebuildPublicTasks();
    scheduleRefresh();
}

void AgendaService::onSourcesChanged() {
    reconnectSourceSignals();
    updateSourceFlags();
    updateTimer();
    prefetchConfiguredSecrets();
    scheduleRefresh();
}

void AgendaService::prefetchConfiguredSecrets() {
    if (!m_agendaCfg)
        return;

    QStringList keys;
    const auto* const calendarSources = m_agendaCfg->calendarSources();
    for (qsizetype i = 0; i < calendarSources->count(); ++i) {
        if (const auto* const source = calendarSources->at(i)) {
            const QString key = source->secretKey().trimmed();
            if (!key.isEmpty())
                keys.append(key);
        }
    }
    const auto* const taskSources = m_agendaCfg->taskSources();
    for (qsizetype i = 0; i < taskSources->count(); ++i) {
        if (const auto* const source = taskSources->at(i)) {
            const QString key = source->secretKey().trimmed();
            if (!key.isEmpty())
                keys.append(key);
        }
    }
    if (keys.isEmpty())
        return;
    keys.removeDuplicates();
    resolveSecretsAsync(keys, {});
}

void AgendaService::resolveSecretsAsync(const QStringList& keys, const std::function<void()>& done) const {
    QStringList pending;
    QHash<QString, quint64> expectedRevisions;
    for (const QString& key : keys) {
        if (!key.isEmpty() && !m_secrets.isResolved(key)) {
            pending.append(key);
            expectedRevisions.insert(key, m_secrets.revision(key));
        }
    }
    pending.removeDuplicates();
    if (pending.isEmpty()) {
        if (done)
            done();
        return;
    }

    const SecretStore store = m_secrets;
    const QPointer<AgendaService> self(const_cast<AgendaService*>(this));
    static_cast<void>(QtConcurrent::run(m_secretPool.get(), [store, pending, expectedRevisions, self, done]() mutable {
        bool anyUpdated = false;
        for (const QString& key : std::as_const(pending)) {
            bool updated = false;
            static_cast<void>(store.resolveIfUnchanged(key, expectedRevisions.value(key), &updated));
            if (updated)
                anyUpdated = true;
        }
        if (!self)
            return;
        QMetaObject::invokeMethod(
            self.data(),
            [self, anyUpdated, done] {
                if (!self)
                    return;
                if (anyUpdated)
                    emit self->secretsChanged();
                if (done)
                    done();
            },
            Qt::QueuedConnection);
    }));
}

void AgendaService::scheduleRefresh() {
    m_configDebounce->start();
}

void AgendaService::updateTimer() {
    if (!m_agendaCfg)
        return;
    const bool shouldRun = timerShouldRun();
    const int intervalSeconds = qBound(1, m_agendaCfg->refreshInterval(), 3600);
    const int intervalMs = intervalSeconds * 1000;

    if (shouldRun) {
        if (m_refreshTimer->interval() != intervalMs)
            m_refreshTimer->setInterval(intervalMs);
        if (!m_refreshTimer->isActive())
            m_refreshTimer->start();
    } else {
        m_refreshTimer->stop();
    }
}

void AgendaService::updateSourceFlags() {
    bool hasCalendar = false;
    bool hasTasks = false;
    bool hasLocal = false;

    if (m_agendaCfg) {
        const auto* const calendarSources = m_agendaCfg->calendarSources();
        for (qsizetype i = 0; i < calendarSources->count(); ++i) {
            if (calendarSourceEnabled(calendarSources->at(i)))
                hasCalendar = true;
        }

        const auto* const taskSources = m_agendaCfg->taskSources();
        for (qsizetype i = 0; i < taskSources->count(); ++i) {
            const auto flags = taskSourceFlags(taskSources->at(i));
            hasTasks = hasTasks || flags.hasTasks;
            hasLocal = hasLocal || flags.hasLocal;
        }
    }

    if (m_hasCalendarSources == hasCalendar && m_hasTaskSources == hasTasks && m_hasLocalTaskSource == hasLocal)
        return;

    m_hasCalendarSources = hasCalendar;
    m_hasTaskSources = hasTasks;
    m_hasLocalTaskSource = hasLocal;
    emit sourcesChanged();
}

QList<AgendaService::CalendarSourceSpec> AgendaService::activeCalendarSources() const {
    QList<CalendarSourceSpec> specs;
    if (!m_agendaCfg)
        return specs;

    const auto* const list = m_agendaCfg->calendarSources();
    for (qsizetype i = 0; i < list->count(); ++i) {
        const auto* const source = list->at(i);
        if (!source || !source->enabled())
            continue;
        const QString type = normalizedSourceType(source->type(), u"ics"_s);
        if (type != u"ics"_s && type != u"caldav"_s)
            continue;
        const QString url = source->url().trimmed();
        if (url.isEmpty())
            continue;
        QString id = source->id().trimmed();
        if (id.isEmpty())
            id = u"calendar-"_s + QString::number(i + 1);
        specs.append(CalendarSourceSpec{
            .id = id,
            .name = source->name().trimmed(),
            .type = type,
            .url = url,
            .username = source->username().trimmed(),
            .color = source->color().trimmed(),
            .secretKey = source->secretKey().trimmed(),
        });
    }
    return specs;
}

QList<AgendaService::TaskSourceSpec> AgendaService::activeTaskSources() const {
    QList<TaskSourceSpec> specs;
    if (!m_agendaCfg)
        return specs;

    const auto* const list = m_agendaCfg->taskSources();
    for (qsizetype i = 0; i < list->count(); ++i) {
        const auto* const source = list->at(i);
        if (!source || !source->enabled())
            continue;
        const QString type = normalizedSourceType(source->type(), u"local"_s);
        if (type != u"local"_s && type != u"todoist"_s && type != u"caldav"_s && type != u"vikunja"_s &&
            type != u"ticktick"_s)
            continue;
        const QString url = source->url().trimmed();
        if (type != u"local"_s && type != u"todoist"_s && type != u"ticktick"_s && url.isEmpty())
            continue;
        QString id = source->id().trimmed();
        if (id.isEmpty())
            id = u"tasks-"_s + QString::number(i + 1);
        specs.append(TaskSourceSpec{
            .id = id,
            .name = source->name().trimmed(),
            .type = type,
            .url = url,
            .username = source->username().trimmed(),
            .readOnlyProjects = source->readOnlyProjects(),
            .secretKey = source->secretKey().trimmed(),
        });
    }
    return specs;
}

QString AgendaService::defaultLocalTaskSourceId() const {
    QSet<QString> existing;
    if (m_agendaCfg) {
        const auto* const list = m_agendaCfg->taskSources();
        for (qsizetype i = 0; i < list->count(); ++i) {
            if (const auto* const source = list->at(i))
                existing.insert(source->id().trimmed());
        }
    }
    if (!existing.contains(u"local-todo"_s))
        return u"local-todo"_s;
    for (int i = 2; i < 1000; ++i) {
        const QString candidate = u"local-todo-"_s + QString::number(i);
        if (!existing.contains(candidate))
            return candidate;
    }
    return u"local-todo"_s;
}

config::AgendaTaskSource* AgendaService::findLocalTaskSource() const {
    if (!m_agendaCfg)
        return nullptr;
    const auto* const list = m_agendaCfg->taskSources();
    config::AgendaTaskSource* fallback = nullptr;
    for (qsizetype i = 0; i < list->count(); ++i) {
        auto* const source = list->at(i);
        if (!source)
            continue;
        if (normalizedSourceType(source->type(), u"local"_s) != u"local"_s)
            continue;
        if (source->enabled())
            return source;
        if (!fallback)
            fallback = source;
    }
    return fallback;
}

void AgendaService::loadCache() {
    QFile file(cacheFilePath());
    if (!file.exists() || !file.open(QIODevice::ReadOnly))
        return;

    const auto doc = QJsonDocument::fromJson(file.readAll());
    if (!doc.isObject())
        return;
    const auto root = doc.object();

    const auto calendarObj = root.value(u"calendar"_s).toObject();
    for (auto it = calendarObj.constBegin(); it != calendarObj.constEnd(); ++it) {
        if (it.value().isArray())
            m_calendarCache.insert(it.key(), it.value().toArray().toVariantList());
    }

    const auto tasksObj = root.value(u"tasks"_s).toObject();
    for (auto it = tasksObj.constBegin(); it != tasksObj.constEnd(); ++it) {
        if (it.value().isArray())
            m_taskCache.insert(it.key(), it.value().toArray().toVariantList());
    }
}

void AgendaService::saveCache() const {
    QJsonObject calendarObj;
    for (auto it = m_calendarCache.constBegin(); it != m_calendarCache.constEnd(); ++it)
        calendarObj.insert(it.key(), QJsonArray::fromVariantList(it.value()));

    QJsonObject tasksObj;
    for (auto it = m_taskCache.constBegin(); it != m_taskCache.constEnd(); ++it)
        tasksObj.insert(it.key(), QJsonArray::fromVariantList(it.value()));

    QJsonObject root;
    root.insert(u"version"_s, 1);
    root.insert(u"calendar"_s, calendarObj);
    root.insert(u"tasks"_s, tasksObj);

    const QString path = cacheFilePath();
    if (!QDir().mkpath(QFileInfo(path).absolutePath()))
        return;

    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    file.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    file.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    if (!file.commit())
        return;
    QFile::setPermissions(path, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
}

void AgendaService::rebuildFromCache() {
    QList<AgendaEvent> calendarEvents;
    const auto calendarSpecs = activeCalendarSources();
    for (const auto& spec : calendarSpecs) {
        const auto it = m_calendarCache.constFind(spec.id);
        if (it == m_calendarCache.constEnd())
            continue;
        const auto maps = toMapList(it.value());
        for (const auto& map : maps)
            calendarEvents.append(eventFromMap(map));
    }
    m_calendarEventsTyped = std::move(calendarEvents);
    rebuildPublicCalendar();

    QList<AgendaTask> allTasks;
    const auto taskSpecs = activeTaskSources();
    for (const auto& spec : taskSpecs) {
        const auto it = m_taskCache.constFind(spec.id);
        if (it == m_taskCache.constEnd())
            continue;
        const auto maps = toMapList(it.value());
        for (const auto& map : maps)
            allTasks.append(taskFromMap(map));
    }
    m_allTasks = std::move(allTasks);
    rebuildPublicTasks();
}

QList<AgendaEvent> AgendaService::visibleCalendarEvents(const QList<AgendaEvent>& events) const {
    const QDate today = QDate::currentDate();
    const QDate selected = parseIsoDate(m_selectedDate);
    const QDate rangeStartDate = today;
    const QDate rangeEndDateExclusive = today.addDays(calendarDays());

    QList<AgendaEvent> filtered;
    for (const auto& event : events) {
        if (dayMode()) {
            if (!selected.isValid())
                continue;
            if (event.displayDate == selected) {
                filtered.append(event);
                continue;
            }
            if (!event.allDay) {
                const QDateTime dayStart(selected, QTime(0, 0), QTimeZone::systemTimeZone());
                const QDateTime dayEnd(selected.addDays(1), QTime(0, 0), QTimeZone::systemTimeZone());
                if (event.end > dayStart && event.start < dayEnd) {
                    AgendaEvent adjusted = event;
                    adjusted.displayDate = selected;
                    filtered.append(adjusted);
                }
            }
        } else if (event.displayDate >= rangeStartDate && event.displayDate < rangeEndDateExclusive) {
            filtered.append(event);
        }
    }

    std::ranges::sort(filtered, [](const AgendaEvent& a, const AgendaEvent& b) {
        if (a.displayDate != b.displayDate)
            return a.displayDate < b.displayDate;
        if (a.allDay != b.allDay)
            return a.allDay;
        if (a.start != b.start)
            return a.start < b.start;
        return a.summary < b.summary;
    });
    return filtered;
}

QList<AgendaTask> AgendaService::visibleTasks(const QList<AgendaTask>& allTasks) const {
    const QDate today = QDate::currentDate();
    const QDate selected = parseIsoDate(m_selectedDate);
    const QDate horizon = today.addDays(taskDays());

    QList<AgendaTask> filtered;
    for (const auto& sourceTask : allTasks) {
        AgendaTask task = sourceTask;
        const QDate due = parseIsoDate(task.dueDate);
        task.overdue = due.isValid() && due < today;
        if (dayMode()) {
            if (!selected.isValid())
                continue;
            if (due == selected)
                filtered.append(task);
        } else if (!due.isValid() || due <= horizon) {
            filtered.append(task);
        }
    }

    std::ranges::sort(filtered, [](const AgendaTask& a, const AgendaTask& b) {
        const QDate dueA = parseIsoDate(a.dueDate);
        const QDate dueB = parseIsoDate(b.dueDate);
        if (dueA.isValid() != dueB.isValid())
            return dueA.isValid();
        if (dueA.isValid() && dueA != dueB)
            return dueA < dueB;
        if (a.priority != b.priority)
            return a.priority > b.priority;
        return a.content.localeAwareCompare(b.content) < 0;
    });
    return filtered;
}

void AgendaService::rebuildPublicCalendar() {
    const auto filtered = visibleCalendarEvents(m_calendarEventsTyped);
    QVariantList maps;
    maps.reserve(filtered.size());
    QVariantList sections;

    QString currentDate;
    QVariantList currentEvents;
    const auto flushSection = [&] {
        if (currentDate.isEmpty())
            return;
        QVariantMap section;
        section.insert(u"date"_s, currentDate);
        section.insert(u"events"_s, currentEvents);
        sections.append(section);
    };

    for (const auto& event : filtered) {
        const QVariantMap map = eventToMap(event);
        const QString date = map.value(u"date"_s).toString();
        if (date != currentDate) {
            flushSection();
            currentDate = date;
            currentEvents.clear();
        }
        currentEvents.append(map);
        maps.append(map);
    }
    flushSection();

    setCalendarEvents(maps);
    setCalendarSections(sections);
}

void AgendaService::rebuildPublicTasks() {
    const QDate today = QDate::currentDate();
    const auto filtered = visibleTasks(m_allTasks);
    QVariantList maps;
    maps.reserve(filtered.size());
    QVariantList sections;

    if (dayMode()) {
        if (!filtered.isEmpty()) {
            QVariantList sectionTasks;
            for (const auto& task : filtered) {
                const QVariantMap map = taskToMap(task, today);
                sectionTasks.append(map);
                maps.append(map);
            }
            QVariantMap section;
            section.insert(u"key"_s, u"day"_s);
            section.insert(u"date"_s, m_selectedDate);
            section.insert(u"tasks"_s, sectionTasks);
            sections.append(section);
        }
    } else {
        QVariantList overdue;
        QVariantList dueToday;
        QVariantList upcoming;
        for (const auto& task : filtered) {
            const QVariantMap map = taskToMap(task, today);
            maps.append(map);
            const QDate due = parseIsoDate(task.dueDate);
            if (due.isValid() && due < today)
                overdue.append(map);
            else if (due.isValid() && due == today)
                dueToday.append(map);
            else
                upcoming.append(map);
        }
        const auto appendSection = [&](const QString& key, const QVariantList& list) {
            if (list.isEmpty())
                return;
            QVariantMap section;
            section.insert(u"key"_s, key);
            section.insert(u"tasks"_s, list);
            sections.append(section);
        };
        appendSection(u"overdue"_s, overdue);
        appendSection(u"today"_s, dueToday);
        appendSection(u"upcoming"_s, upcoming);
    }

    setTasks(maps);
    setTaskSections(sections);
}

void AgendaService::setCalendarEvents(const QVariantList& value) {
    if (m_calendarEvents == value)
        return;
    m_calendarEvents = value;
    emit calendarEventsChanged();
}

void AgendaService::setCalendarSections(const QVariantList& value) {
    if (m_calendarSections == value)
        return;
    m_calendarSections = value;
    emit calendarSectionsChanged();
}

void AgendaService::setTasks(const QVariantList& value) {
    if (m_tasks == value)
        return;
    m_tasks = value;
    emit tasksChanged();
}

void AgendaService::setTaskSections(const QVariantList& value) {
    if (m_taskSections == value)
        return;
    m_taskSections = value;
    emit taskSectionsChanged();
}

void AgendaService::setSelectedDateInternal(const QString& value) {
    if (m_selectedDate == value)
        return;
    const bool wasDayMode = dayMode();
    m_selectedDate = value;
    emit selectedDateChanged();
    if (wasDayMode != dayMode())
        emit dayModeChanged();
}

void AgendaService::setLoadingCalendar(bool value) {
    if (m_loadingCalendar == value)
        return;
    m_loadingCalendar = value;
    emit loadingCalendarChanged();
}

void AgendaService::setLoadingTasks(bool value) {
    if (m_loadingTasks == value)
        return;
    m_loadingTasks = value;
    emit loadingTasksChanged();
}

void AgendaService::setCalendarStale(bool value) {
    if (m_calendarStale == value)
        return;
    m_calendarStale = value;
    emit calendarStaleChanged();
}

void AgendaService::setTasksStale(bool value) {
    if (m_tasksStale == value)
        return;
    m_tasksStale = value;
    emit tasksStaleChanged();
}

void AgendaService::setCalendarError(const QString& value) {
    if (m_calendarError == value)
        return;
    m_calendarError = value;
    emit calendarErrorChanged();
}

void AgendaService::setTasksError(const QString& value) {
    if (m_tasksError == value)
        return;
    m_tasksError = value;
    emit tasksErrorChanged();
}

void AgendaService::abortReplies(QList<QPointer<QNetworkReply>>& replies) {
    // Shallow copy first so clearing the list does not detach while iterating.

    const auto copy = replies;
    replies.clear();
    for (const auto& reply : copy) {
        if (reply)
            reply->abort();
    }
}

void AgendaService::request(const QByteArray& method, const QUrl& url, const QByteArray& auth,
    const QHash<QByteArray, QByteArray>& headers, const QByteArray& body, const QString& sourceName,
    QList<QPointer<QNetworkReply>>* replies,
    const std::function<void(bool ok, const QByteArray& data, const QString& error)>& callback) {
    Q_UNUSED(sourceName)

    QNetworkRequest req(url);
    req.setTransferTimeout(k_transferTimeoutMs);
    if (!auth.isEmpty()) {
        req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::UserVerifiedRedirectPolicy);
        req.setRawHeader("Authorization", auth);
    } else {
        req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    }
    req.setHeader(QNetworkRequest::UserAgentHeader, u"caelestia-shell/agenda"_s);
    for (auto it = headers.constBegin(); it != headers.constEnd(); ++it)
        req.setRawHeader(it.key(), it.value());

    QNetworkReply* reply = method == "GET" ? m_nam->get(req) : m_nam->sendCustomRequest(req, method, body);
    if (replies)
        replies->append(reply);

    if (!auth.isEmpty()) {
        const QPointer<QNetworkReply> replyGuard(reply);
        connect(reply, &QNetworkReply::redirected, this, [replyGuard, originalUrl = url](const QUrl& redirectUrl) {
            QNetworkReply* const guard = replyGuard.data();
            if (!guard)
                return;
            const bool downgrade = originalUrl.scheme().compare(u"https"_s, Qt::CaseInsensitive) == 0 &&
                                   redirectUrl.scheme().compare(u"http"_s, Qt::CaseInsensitive) == 0;
            if (!downgrade && isSameOrigin(originalUrl, redirectUrl))
                guard->redirectAllowed();
            else
                guard->abort();
        });
    }

    connect(reply, &QNetworkReply::finished, this, [reply, callback] {
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const auto netError = reply->error();
        const QByteArray data = reply->readAll();
        QString detail;
        if (netError != QNetworkReply::NoError || status < 200 || status >= 300)
            detail = describeReplyError(reply, status, netError);
        reply->deleteLater();
        callback(detail.isEmpty(), data, detail);
    });
}

void AgendaService::getJson(const QUrl& url, const QByteArray& auth, const QString& sourceName,
    QList<QPointer<QNetworkReply>>* replies,
    const std::function<void(bool ok, const QJsonDocument& doc, const QString& error)>& callback) {
    request("GET", url, auth, {}, {}, sourceName, replies,
        [callback](bool ok, const QByteArray& data, const QString& error) {
            if (!ok) {
                callback(false, {}, error);
                return;
            }
            QJsonParseError parseError;
            const QJsonDocument doc = QJsonDocument::fromJson(data, &parseError);
            if (parseError.error != QJsonParseError::NoError) {
                callback(false, {}, u"invalid JSON response"_s);
                return;
            }
            callback(true, doc, {});
        });
}

void AgendaService::fetchPaginated(const QUrl& baseUrl, const QString& path, const QByteArray& auth,
    const QString& sourceName, QList<QPointer<QNetworkReply>>* replies,
    const std::function<void(bool ok, const QJsonArray& items, const QString& error)>& callback) {
    const auto state = std::make_shared<PaginationState>();
    state->baseUrl = baseUrl;
    state->path = path;
    state->auth = auth;
    state->sourceName = sourceName;
    state->replies = replies;
    state->generation = m_taskGeneration;
    state->callback = callback;
    fetchPaginatedPage(state, {});
}

void AgendaService::fetchPaginatedPage(const std::shared_ptr<PaginationState>& state, const QString& cursor) {
    if (state->generation != m_taskGeneration)
        return;

    const QString base = state->baseUrl.toString(QUrl::StripTrailingSlash);
    QUrl url(base + state->path);
    if (!cursor.isEmpty()) {
        QUrlQuery query;
        query.addQueryItem(u"cursor"_s, cursor);
        url.setQuery(query);
    }
    getJson(url, state->auth, state->sourceName, state->replies,
        [this, state](bool ok, const QJsonDocument& doc, const QString& error) {
            if (state->generation != m_taskGeneration)
                return;
            if (!ok) {
                state->callback(false, {}, error);
                return;
            }
            QJsonArray items;
            QString nextCursor;
            if (doc.isArray()) {
                items = doc.array();
            } else if (doc.isObject()) {
                const auto obj = doc.object();
                if (obj.value(u"results"_s).isArray())
                    items = obj.value(u"results"_s).toArray();
                else if (obj.value(u"tasks"_s).isArray())
                    items = obj.value(u"tasks"_s).toArray();
                else if (obj.value(u"projects"_s).isArray())
                    items = obj.value(u"projects"_s).toArray();
                nextCursor = obj.value(u"next_cursor"_s).toString();
                if (nextCursor.isEmpty())
                    nextCursor = obj.value(u"nextCursor"_s).toString();
            } else {
                state->callback(false, {}, u"invalid JSON response"_s);
                return;
            }

            for (const auto& item : std::as_const(items))
                state->items.append(item);
            ++state->pages;
            if (!nextCursor.isEmpty() && state->pages < k_maxPaginationPages) {
                fetchPaginatedPage(state, nextCursor);
            } else {
                state->callback(true, state->items, {});
            }
        });
}

void AgendaService::fetchVikunjaPage(const std::shared_ptr<VikunjaPaginationState>& state) {
    if (state->generation != m_taskGeneration)
        return;

    const QString separator = state->endpoint.contains(u'?') ? u"&"_s : u"?"_s;
    const QUrl url(state->endpoint + separator + u"page="_s + QString::number(state->page) + u"&per_page="_s +
                   QString::number(k_vikunjaPerPage));
    getJson(url, state->auth, state->sourceName, state->replies,
        [this, state](bool ok, const QJsonDocument& doc, const QString& error) {
            if (state->generation != m_taskGeneration)
                return;
            if (!ok) {
                state->callback(false, {}, error);
                return;
            }
            QJsonArray pageItems;
            if (doc.isArray()) {
                pageItems = doc.array();
            } else if (doc.isObject()) {
                pageItems = doc.object().value(state->listKey).toArray();
            } else {
                state->callback(false, {}, u"invalid JSON response"_s);
                return;
            }
            for (const auto& item : std::as_const(pageItems))
                state->items.append(item);
            const int received = static_cast<int>(pageItems.size());
            if (received < k_vikunjaPerPage || state->page >= k_maxVikunjaPages) {
                state->callback(true, state->items, {});
                return;
            }
            ++state->page;
            fetchVikunjaPage(state);
        });
}

void AgendaService::finishTickTickFetch(const std::shared_ptr<TickTickFetchState>& state) {
    if (state->successes == 0 && state->failures > 0) {
        state->callback(false, {}, state->lastError.isEmpty() ? QStringLiteral("request failed") : state->lastError);
        return;
    }
    state->callback(true, state->allTasks, {});
}

void AgendaService::appendTickTickProjectTasks(
    const std::shared_ptr<TickTickFetchState>& state, const TickTickProjectEntry& entry, const QJsonDocument& dataDoc) {
    auto tasks = parseTickTickTasks(dataDoc.object(), entry.name, state->spec.readOnlyProjects, QDate::currentDate());
    const QString sourceId = state->spec.id;
    const QString sourceName = state->spec.name.isEmpty() ? sourceId : state->spec.name;
    for (auto& task : tasks) {
        task.sourceId = sourceId;
        task.sourceName = sourceName;
        task.username = state->spec.username;
        task.secretKey = state->spec.secretKey;
        if (!task.id.startsWith(sourceId + u':'))
            task.id = sourceId + u':' + task.id;
        task.kind = u"ticktick"_s;
        if (task.projectId.isEmpty())
            task.projectId = entry.id;
        task.sourceUrl = state->base;
        if (task.remoteId.isEmpty())
            task.remoteId = task.id.section(u':', -1);
    }
    state->allTasks.append(tasks);
}

void AgendaService::applyTickTickProjectResult(const std::shared_ptr<TickTickFetchState>& state,
    const TickTickProjectEntry& entry, qsizetype index, bool dataOk, const QJsonDocument& dataDoc,
    const QString& dataError) {
    if (state->generation != m_taskGeneration)
        return;
    if (!dataOk) {
        ++state->failures;
        state->lastError = dataError;
    } else {
        appendTickTickProjectTasks(state, entry, dataDoc);
        ++state->successes;
    }
    fetchTickTickProject(state, index + 1);
}

void AgendaService::fetchTickTickProject(const std::shared_ptr<TickTickFetchState>& state, qsizetype index) {
    if (state->generation != m_taskGeneration)
        return;

    if (index >= state->projects.size()) {
        finishTickTickFetch(state);
        return;
    }

    const auto entry = state->projects.at(index);
    const QString encodedId = QString::fromLatin1(QUrl::toPercentEncoding(entry.id));
    const QUrl url(state->base + u"/open/v1/project/"_s + encodedId + u"/data"_s);
    getJson(url, state->auth, state->sourceName, state->replies,
        [this, state, entry, index](bool dataOk, const QJsonDocument& dataDoc, const QString& dataError) {
            applyTickTickProjectResult(state, entry, index, dataOk, dataDoc, dataError);
        });
}

void AgendaService::refreshAll() {
    if (!showAgenda())
        return;
    if (showCalendar())
        refreshCalendar();
    if (showTasks())
        refreshTasks();
}

void AgendaService::refreshCalendar() {
    if (!showAgenda() || !showCalendar())
        return;

    const auto specs = activeCalendarSources();
    ++m_calendarGeneration;
    abortReplies(m_calendarReplies);

    if (specs.isEmpty()) {
        if (!m_calendarCache.isEmpty()) {
            m_calendarCache.clear();
            saveCache();
        }
        m_calendarEventsTyped.clear();
        rebuildPublicCalendar();
        setLoadingCalendar(false);
        setCalendarError({});
        setCalendarStale(false);
        return;
    }

    QStringList missingKeys;
    for (const auto& spec : specs) {
        if (!spec.secretKey.isEmpty() && !m_secrets.isResolved(spec.secretKey))
            missingKeys.append(spec.secretKey);
    }
    missingKeys.removeDuplicates();
    if (!missingKeys.isEmpty()) {
        const int generation = m_calendarGeneration;
        setLoadingCalendar(true);
        setCalendarError({});
        setCalendarStale(false);
        resolveSecretsAsync(missingKeys, [this, generation, specs] {
            if (generation != m_calendarGeneration)
                return;
            dispatchCalendarRefresh(specs);
        });
        return;
    }

    dispatchCalendarRefresh(specs);
}

void AgendaService::dispatchCalendarRefresh(const QList<CalendarSourceSpec>& specs) {
    if (specs.isEmpty())
        return;

    const QDate today = QDate::currentDate();
    const bool isDayMode = dayMode();
    const QDate startDate = isDayMode ? parseIsoDate(m_selectedDate) : today;
    const QDate validStart = startDate.isValid() ? startDate : today;
    const QTimeZone tz = QTimeZone::systemTimeZone();

    const auto state = std::make_shared<CalendarRefreshState>();
    state->generation = m_calendarGeneration;
    state->isDayMode = isDayMode;
    state->rangeStart = QDateTime(validStart, QTime(0, 0), tz);
    state->rangeEnd = QDateTime(validStart.addDays(isDayMode ? 1 : calendarDays()), QTime(0, 0), tz);
    state->sources = specs;
    state->remaining = static_cast<int>(specs.size());

    setLoadingCalendar(true);
    setCalendarError({});
    setCalendarStale(false);

    for (const auto& spec : specs) {
        startCalendarSource(spec, state, [this, state] {
            onCalendarSourceDone(state);
        });
    }
}

void AgendaService::onCalendarSourceDone(const std::shared_ptr<CalendarRefreshState>& state) {
    if (state->generation != m_calendarGeneration)
        return;
    if (--state->remaining > 0)
        return;
    finalizeCalendar(state);
}

void AgendaService::finalizeCalendar(const std::shared_ptr<CalendarRefreshState>& state) {
    if (state->generation != m_calendarGeneration)
        return;

    QList<AgendaEvent> combined;
    QHash<QString, QVariantList> newCache;
    for (const auto& spec : std::as_const(state->sources)) {
        QVariantList cacheList;
        if (state->results.contains(spec.id)) {
            const auto& events = state->results.value(spec.id);
            for (const auto& event : events) {
                if (!state->isDayMode)
                    cacheList.append(eventToMap(event));
                combined.append(event);
            }
        } else if (state->failed.contains(spec.id) && m_calendarCache.contains(spec.id)) {
            cacheList = m_calendarCache.value(spec.id);
            const auto maps = toMapList(cacheList);
            for (const auto& map : maps)
                combined.append(eventFromMap(map));
        }
        if (!state->isDayMode)
            newCache.insert(spec.id, cacheList);
    }

    if (!state->isDayMode) {
        m_calendarCache = std::move(newCache);
        saveCache();
    }
    m_calendarEventsTyped = std::move(combined);
    rebuildPublicCalendar();
    setLoadingCalendar(false);
    setCalendarError(state->errors.join(u"\n"_s));
    setCalendarStale(state->hadFailure);
}

void AgendaService::refreshTasks() {
    if (!showAgenda() || !showTasks())
        return;

    const auto specs = activeTaskSources();
    ++m_taskGeneration;
    abortReplies(m_taskReplies);

    if (specs.isEmpty()) {
        if (!m_taskCache.isEmpty()) {
            m_taskCache.clear();
            saveCache();
        }
        m_allTasks.clear();
        rebuildPublicTasks();
        setLoadingTasks(false);
        setTasksError({});
        setTasksStale(false);
        return;
    }

    QStringList missingKeys;
    for (const auto& spec : specs) {
        if (!spec.secretKey.isEmpty() && !m_secrets.isResolved(spec.secretKey))
            missingKeys.append(spec.secretKey);
    }
    missingKeys.removeDuplicates();
    if (!missingKeys.isEmpty()) {
        const int generation = m_taskGeneration;
        setLoadingTasks(true);
        setTasksError({});
        setTasksStale(false);
        resolveSecretsAsync(missingKeys, [this, generation, specs] {
            if (generation != m_taskGeneration)
                return;
            dispatchTaskRefresh(specs);
        });
        return;
    }

    dispatchTaskRefresh(specs);
}

void AgendaService::dispatchTaskRefresh(const QList<TaskSourceSpec>& specs) {
    if (specs.isEmpty())
        return;

    const auto state = std::make_shared<TaskRefreshState>();
    state->generation = m_taskGeneration;
    state->sources = specs;
    state->remaining = static_cast<int>(specs.size());

    setLoadingTasks(true);
    setTasksError({});
    setTasksStale(false);

    for (const auto& spec : specs) {
        startTaskSource(spec, state, [this, state] {
            onTaskSourceDone(state);
        });
    }
}

void AgendaService::onTaskSourceDone(const std::shared_ptr<TaskRefreshState>& state) {
    if (state->generation != m_taskGeneration)
        return;
    if (--state->remaining > 0)
        return;
    finalizeTasks(state);
}

void AgendaService::finalizeTasks(const std::shared_ptr<TaskRefreshState>& state) {
    if (state->generation != m_taskGeneration)
        return;

    QList<AgendaTask> combined;
    QHash<QString, QVariantList> newCache;
    for (const auto& spec : std::as_const(state->sources)) {
        QVariantList cacheList;
        if (state->results.contains(spec.id)) {
            const auto& tasks = state->results.value(spec.id);
            for (const auto& task : tasks) {
                cacheList.append(taskToCacheMap(task));
                combined.append(task);
            }
        } else if (state->failed.contains(spec.id) && m_taskCache.contains(spec.id)) {
            cacheList = m_taskCache.value(spec.id);
            const auto maps = toMapList(cacheList);
            for (const auto& map : maps)
                combined.append(taskFromMap(map));
        }
        newCache.insert(spec.id, cacheList);
    }

    m_taskCache = std::move(newCache);
    m_allTasks = std::move(combined);
    rebuildPublicTasks();
    setLoadingTasks(false);
    setTasksError(state->errors.join(u"\n"_s));
    setTasksStale(state->hadFailure);
    saveCache();
}

void AgendaService::failCalendarSource(const std::shared_ptr<CalendarRefreshState>& state,
    const CalendarSourceSpec& spec, const QString& sourceName, const std::function<void()>& done,
    const QString& detail) {
    state->hadFailure = true;
    state->failed.insert(spec.id);
    const QString message = sourceError(sourceName, detail);
    if (!state->errors.contains(message))
        state->errors.append(message);
    done();
}

void AgendaService::succeedCalendarSource(const std::shared_ptr<CalendarRefreshState>& state,
    const CalendarSourceSpec& spec, const std::function<void()>& done, QList<AgendaEvent> events) {
    state->results.insert(spec.id, std::move(events));
    done();
}

void AgendaService::enrichCalendarEvents(const CalendarSourceSpec& spec, QList<AgendaEvent>& events) {
    for (auto& event : events) {
        event.sourceId = spec.id;
        event.calendar = spec.name.isEmpty() ? spec.id : spec.name;
        event.color = spec.color;
        if (!event.id.startsWith(spec.id + u':'))
            event.id = spec.id + u':' + event.id;
    }
}

void AgendaService::startCalDavCalendarSource(const CalendarSourceSpec& spec,
    const std::shared_ptr<CalendarRefreshState>& state, const QString& sourceName, const QString& secret,
    const std::function<void()>& done) {
    const QUrl url(spec.url);
    if (!isValidHttpUrl(url)) {
        failCalendarSource(state, spec, sourceName, done, u"invalid URL"_s);
        return;
    }
    const QByteArray body = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
                            "<C:calendar-query xmlns:D=\"DAV:\" xmlns:C=\"urn:ietf:params:xml:ns:caldav\">\n"
                            "  <D:prop>\n"
                            "    <D:getetag/>\n"
                            "    <C:calendar-data/>\n"
                            "  </D:prop>\n"
                            "  <C:filter>\n"
                            "    <C:comp-filter name=\"VCALENDAR\">\n"
                            "      <C:comp-filter name=\"VEVENT\"/>\n"
                            "    </C:comp-filter>\n"
                            "  </C:filter>\n"
                            "</C:calendar-query>\n";
    QHash<QByteArray, QByteArray> headers;
    headers.insert("Depth", "1");
    headers.insert("Content-Type", "application/xml; charset=utf-8");
    request("REPORT", url, authHeaderFor(spec.username, secret), headers, body, sourceName, &m_calendarReplies,
        [state, spec, sourceName, done](bool ok, const QByteArray& data, const QString& error) {
            if (!ok) {
                failCalendarSource(state, spec, sourceName, done, error);
                return;
            }
            const QString xml = QString::fromUtf8(data);
            if (!xml.contains(u"multistatus"_s, Qt::CaseInsensitive)) {
                failCalendarSource(state, spec, sourceName, done, u"invalid CalDAV response"_s);
                return;
            }
            QList<AgendaEvent> events;
            const auto items = parseCalDavMultiStatus(xml);
            for (const auto& item : items) {
                if (item.calendarData.isEmpty())
                    continue;
                events.append(parseICalEvents(item.calendarData, state->rangeStart, state->rangeEnd));
            }
            enrichCalendarEvents(spec, events);
            succeedCalendarSource(state, spec, done, std::move(events));
        });
}

void AgendaService::startRemoteCalendarSource(const CalendarSourceSpec& spec,
    const std::shared_ptr<CalendarRefreshState>& state, const QString& sourceName, const QString& secret,
    const std::function<void()>& done) {
    const QUrl url = normalizeRemoteUrl(spec.url);
    if (!isValidHttpUrl(url)) {
        failCalendarSource(state, spec, sourceName, done, u"invalid URL"_s);
        return;
    }
    QHash<QByteArray, QByteArray> headers;
    headers.insert("Accept", "text/calendar, */*;q=0.1");
    request("GET", url, authHeaderFor(spec.username, secret), headers, {}, sourceName, &m_calendarReplies,
        [state, spec, sourceName, done](bool ok, const QByteArray& data, const QString& error) {
            if (!ok) {
                failCalendarSource(state, spec, sourceName, done, error);
                return;
            }
            auto events = parseICalEvents(QString::fromUtf8(data), state->rangeStart, state->rangeEnd);
            enrichCalendarEvents(spec, events);
            succeedCalendarSource(state, spec, done, std::move(events));
        });
}

void AgendaService::startLocalCalendarSource(const CalendarSourceSpec& spec,
    const std::shared_ptr<CalendarRefreshState>& state, const QString& sourceName, const std::function<void()>& done) {
    const QString path = localPathFromUrl(spec.url);
    const QFileInfo info(path);
    if (!info.exists()) {
        failCalendarSource(state, spec, sourceName, done, u"file not found"_s);
        return;
    }

    QList<AgendaEvent> events;
    if (info.isDir()) {
        QStringList files;
        QDirIterator it(path, { u"*.ics"_s }, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext())
            files.append(it.next());
        files.sort();
        for (const QString& filePath : std::as_const(files)) {
            QFile file(filePath);
            if (!file.open(QIODevice::ReadOnly))
                continue;
            events.append(parseICalEvents(QString::fromUtf8(file.readAll()), state->rangeStart, state->rangeEnd));
        }
    } else {
        QFile file(path);
        if (!file.open(QIODevice::ReadOnly)) {
            failCalendarSource(state, spec, sourceName, done, u"unable to read file"_s);
            return;
        }
        events = parseICalEvents(QString::fromUtf8(file.readAll()), state->rangeStart, state->rangeEnd);
    }
    enrichCalendarEvents(spec, events);
    succeedCalendarSource(state, spec, done, std::move(events));
}

void AgendaService::startCalendarSource(const CalendarSourceSpec& spec,
    const std::shared_ptr<CalendarRefreshState>& state, const std::function<void()>& done) {
    const QString sourceName = spec.name.isEmpty() ? spec.id : spec.name;
    const QString secret = spec.secretKey.isEmpty() ? QString() : m_secrets.cached(spec.secretKey);
    if (!spec.secretKey.isEmpty() && secret.isEmpty()) {
        failCalendarSource(state, spec, sourceName, done, u"credentials missing"_s);
        return;
    }
    if (spec.type == u"caldav"_s) {
        startCalDavCalendarSource(spec, state, sourceName, secret, done);
        return;
    }
    if (isRemoteUrl(spec.url)) {
        startRemoteCalendarSource(spec, state, sourceName, secret, done);
        return;
    }
    startLocalCalendarSource(spec, state, sourceName, done);
}

void AgendaService::failTaskSource(const std::shared_ptr<TaskRefreshState>& state, const TaskSourceSpec& spec,
    const QString& sourceName, const std::function<void()>& done, const QString& detail) {
    state->hadFailure = true;
    state->failed.insert(spec.id);
    const QString message = sourceError(sourceName, detail);
    if (!state->errors.contains(message))
        state->errors.append(message);
    done();
}

void AgendaService::succeedTaskSource(const std::shared_ptr<TaskRefreshState>& state, const TaskSourceSpec& spec,
    const std::function<void()>& done, QList<AgendaTask> tasks) {
    state->results.insert(spec.id, std::move(tasks));
    done();
}

void AgendaService::enrichTasks(const TaskSourceSpec& spec, QList<AgendaTask>& tasks) {
    for (auto& task : tasks) {
        task.sourceId = spec.id;
        task.sourceName = spec.name.isEmpty() ? spec.id : spec.name;
        task.username = spec.username;
        task.secretKey = spec.secretKey;
        if (!task.id.startsWith(spec.id + u':'))
            task.id = spec.id + u':' + task.id;
    }
}

void AgendaService::startLocalTaskSource(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
    const QString& sourceName, const std::function<void()>& done) {
    const QString path = spec.url.isEmpty() ? defaultTodoTxtPath() : localPathFromUrl(spec.url);
    QString content;
    QFile file(path);
    if (file.exists()) {
        if (!file.open(QIODevice::ReadOnly)) {
            failTaskSource(state, spec, sourceName, done, u"unable to read task file"_s);
            return;
        }
        content = QString::fromUtf8(file.readAll());
    }
    auto tasks = parseTodoTxt(content, QDate::currentDate());
    enrichTasks(spec, tasks);
    for (auto& task : tasks) {
        task.kind = u"local"_s;
        task.sourceUrl = path;
    }
    succeedTaskSource(state, spec, done, std::move(tasks));
}

void AgendaService::startCalDavTaskSource(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
    const QString& sourceName, const QString& secret, const std::function<void()>& done) {
    const QUrl url(spec.url);
    if (!isValidHttpUrl(url)) {
        failTaskSource(state, spec, sourceName, done, u"invalid URL"_s);
        return;
    }
    const QByteArray body = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
                            "<C:calendar-query xmlns:D=\"DAV:\" xmlns:C=\"urn:ietf:params:xml:ns:caldav\">\n"
                            "  <D:prop>\n"
                            "    <D:getetag/>\n"
                            "    <C:calendar-data/>\n"
                            "  </D:prop>\n"
                            "  <C:filter>\n"
                            "    <C:comp-filter name=\"VCALENDAR\">\n"
                            "      <C:comp-filter name=\"VTODO\"/>\n"
                            "    </C:comp-filter>\n"
                            "  </C:filter>\n"
                            "</C:calendar-query>\n";
    QHash<QByteArray, QByteArray> headers;
    headers.insert("Depth", "1");
    headers.insert("Content-Type", "application/xml; charset=utf-8");
    request("REPORT", url, authHeaderFor(spec.username, secret), headers, body, sourceName, &m_taskReplies,
        [state, spec, sourceName, done](bool ok, const QByteArray& data, const QString& error) {
            if (!ok) {
                failTaskSource(state, spec, sourceName, done, error);
                return;
            }
            const QString xml = QString::fromUtf8(data);
            if (!xml.contains(u"multistatus"_s, Qt::CaseInsensitive)) {
                failTaskSource(state, spec, sourceName, done, u"invalid CalDAV response"_s);
                return;
            }
            QList<AgendaTask> tasks;
            const auto items = parseCalDavMultiStatus(xml);
            for (const auto& item : items) {
                if (item.calendarData.isEmpty())
                    continue;
                const auto parsedTasks = parseICalTasks(item.calendarData);
                for (const auto& parsed : parsedTasks) {
                    AgendaTask task = parsed;
                    task.kind = u"caldav"_s;
                    task.href = item.href;
                    task.etag = item.etag;
                    task.rawIcs = item.calendarData;
                    task.sourceUrl = spec.url;
                    tasks.append(std::move(task));
                }
            }
            enrichTasks(spec, tasks);
            succeedTaskSource(state, spec, done, std::move(tasks));
        });
}

void AgendaService::fetchTodoistTasks(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
    const QString& base, const QUrl& baseUrl, const QString& sourceName, const QByteArray& auth,
    const std::function<void()>& done, const QHash<QString, QString>& projects) {
    fetchPaginated(baseUrl, u"/tasks"_s, auth, sourceName, &m_taskReplies,
        [this, spec, base, state, sourceName, done, projects](
            bool tasksOk, const QJsonArray& tasksArray, const QString& tasksError) {
            if (state->generation != m_taskGeneration)
                return;
            if (!tasksOk) {
                failTaskSource(state, spec, sourceName, done, tasksError);
                return;
            }
            auto tasks = parseTodoistTasks(tasksArray, projects, spec.readOnlyProjects, QDate::currentDate());
            enrichTasks(spec, tasks);
            for (auto& task : tasks) {
                task.kind = u"todoist"_s;
                task.sourceUrl = base;
                if (task.remoteId.isEmpty())
                    task.remoteId = task.id.section(u':', -1);
            }
            succeedTaskSource(state, spec, done, std::move(tasks));
        });
}

void AgendaService::startTodoistTaskSource(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
    const QString& sourceName, const QString& secret, const std::function<void()>& done) {
    QString base = spec.url.isEmpty() ? u"https://api.todoist.com/api/v1"_s : spec.url;
    while (base.endsWith(u'/'))
        base.chop(1);
    const QUrl baseUrl(base);
    if (!isValidHttpUrl(baseUrl)) {
        failTaskSource(state, spec, sourceName, done, u"invalid URL"_s);
        return;
    }
    const QByteArray auth = "Bearer " + secret.toUtf8();
    fetchPaginated(baseUrl, u"/projects"_s, auth, sourceName, &m_taskReplies,
        [this, spec, base, baseUrl, auth, sourceName, state, done](
            bool ok, const QJsonArray& projectsArray, const QString& error) {
            if (state->generation != m_taskGeneration)
                return;
            if (!ok) {
                failTaskSource(state, spec, sourceName, done, error);
                return;
            }
            const auto projects = parseTodoistProjects(projectsArray);
            fetchTodoistTasks(spec, state, base, baseUrl, sourceName, auth, done, projects);
        });
}

void AgendaService::fetchVikunjaTasks(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
    const QString& base, const QString& sourceName, const QByteArray& auth, const std::function<void()>& done,
    const QHash<QString, QString>& projects) {
    const auto tasksState = std::make_shared<VikunjaPaginationState>();
    tasksState->endpoint = base + u"/api/v1/tasks/all?filter=done%20%3D%20false"_s;
    tasksState->auth = auth;
    tasksState->sourceName = sourceName;
    tasksState->listKey = u"tasks"_s;
    tasksState->replies = &m_taskReplies;
    tasksState->generation = state->generation;
    tasksState->callback = [this, spec, base, state, sourceName, done, projects](
                               bool tasksOk, const QJsonArray& tasksArray, const QString& tasksError) {
        if (state->generation != m_taskGeneration)
            return;
        if (!tasksOk) {
            failTaskSource(state, spec, sourceName, done, tasksError);
            return;
        }
        auto tasks = parseVikunjaTasks(tasksArray, projects, spec.readOnlyProjects, QDate::currentDate());
        enrichTasks(spec, tasks);
        for (auto& task : tasks) {
            task.kind = u"vikunja"_s;
            task.sourceUrl = base;
            if (task.remoteId.isEmpty())
                task.remoteId = task.id.section(u':', -1);
            if (task.url.isEmpty() && !task.remoteId.isEmpty())
                task.url = base + u"/tasks/"_s + task.remoteId;
        }
        succeedTaskSource(state, spec, done, std::move(tasks));
    };
    fetchVikunjaPage(tasksState);
}

void AgendaService::startVikunjaTaskSource(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
    const QString& sourceName, const QString& secret, const std::function<void()>& done) {
    QString base = spec.url;
    while (base.endsWith(u'/'))
        base.chop(1);
    const QUrl baseUrl(base);
    if (!isValidHttpUrl(baseUrl)) {
        failTaskSource(state, spec, sourceName, done, u"invalid URL"_s);
        return;
    }
    const QByteArray auth = "Bearer " + secret.toUtf8();
    const auto projectsState = std::make_shared<VikunjaPaginationState>();
    projectsState->endpoint = base + u"/api/v1/projects"_s;
    projectsState->auth = auth;
    projectsState->sourceName = sourceName;
    projectsState->listKey = u"projects"_s;
    projectsState->replies = &m_taskReplies;
    projectsState->generation = state->generation;
    projectsState->callback = [this, spec, base, auth, sourceName, state, done](
                                  bool ok, const QJsonArray& projectsArray, const QString& error) {
        if (state->generation != m_taskGeneration)
            return;
        if (!ok) {
            failTaskSource(state, spec, sourceName, done, error);
            return;
        }
        const auto projects = parseVikunjaProjects(projectsArray);
        fetchVikunjaTasks(spec, state, base, sourceName, auth, done, projects);
    };
    fetchVikunjaPage(projectsState);
}

QList<AgendaService::TickTickProjectEntry> AgendaService::parseTickTickProjectEntries(const QJsonArray& projectsArray) {
    QList<TickTickProjectEntry> projects;
    for (const auto& value : std::as_const(projectsArray)) {
        const auto obj = value.toObject();
        QString id;
        if (obj.value(u"id"_s).isString())
            id = obj.value(u"id"_s).toString();
        else if (obj.value(u"id"_s).isDouble())
            id = QString::number(static_cast<qint64>(obj.value(u"id"_s).toDouble()));
        if (id.isEmpty())
            continue;
        QString name = obj.value(u"name"_s).toString();
        if (name.isEmpty())
            name = id;
        projects.append(TickTickProjectEntry{ .id = id, .name = name });
    }
    bool hasInbox = false;
    for (const auto& entry : std::as_const(projects)) {
        if (entry.id.compare(u"inbox"_s, Qt::CaseInsensitive) == 0) {
            hasInbox = true;
            break;
        }
    }
    if (!hasInbox)
        projects.prepend(TickTickProjectEntry{ .id = u"inbox"_s, .name = u"Inbox"_s });
    return projects;
}

void AgendaService::startTickTickProjectsFetch(const TaskSourceSpec& spec,
    const std::shared_ptr<TaskRefreshState>& state, const QString& base, const QString& sourceName,
    const QByteArray& auth, const std::function<void()>& done, const QJsonDocument& projectsDoc) {
    QJsonArray projectsArray;
    if (projectsDoc.isArray())
        projectsArray = projectsDoc.array();
    else if (projectsDoc.isObject())
        projectsArray = projectsDoc.object().value(u"projects"_s).toArray();

    const auto fetchState = std::make_shared<TickTickFetchState>();
    fetchState->spec = spec;
    fetchState->base = base;
    fetchState->sourceName = sourceName;
    fetchState->auth = auth;
    fetchState->replies = &m_taskReplies;
    fetchState->generation = state->generation;
    fetchState->projects = parseTickTickProjectEntries(projectsArray);
    fetchState->callback = [state, spec, sourceName, done](
                               bool tickOk, const QList<AgendaTask>& tasks, const QString& tickError) {
        if (tickOk)
            succeedTaskSource(state, spec, done, tasks);
        else
            failTaskSource(state, spec, sourceName, done, tickError);
    };
    fetchTickTickProject(fetchState, 0);
}

void AgendaService::startTickTickTaskSource(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
    const QString& sourceName, const QString& secret, const std::function<void()>& done) {
    QString base = spec.url.isEmpty() ? u"https://api.ticktick.com"_s : spec.url;
    while (base.endsWith(u'/'))
        base.chop(1);
    const QUrl baseUrl(base);
    if (!isValidHttpUrl(baseUrl)) {
        failTaskSource(state, spec, sourceName, done, u"invalid URL"_s);
        return;
    }
    const QByteArray auth = "Bearer " + secret.toUtf8();
    getJson(QUrl(base + u"/open/v1/project"_s), auth, sourceName, &m_taskReplies,
        [this, spec, base, auth, sourceName, state, done](
            bool ok, const QJsonDocument& projectsDoc, const QString& error) {
            if (state->generation != m_taskGeneration)
                return;
            if (!ok) {
                failTaskSource(state, spec, sourceName, done, error);
                return;
            }
            startTickTickProjectsFetch(spec, state, base, sourceName, auth, done, projectsDoc);
        });
}

void AgendaService::startTaskSource(
    const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state, const std::function<void()>& done) {
    const QString sourceName = spec.name.isEmpty() ? spec.id : spec.name;
    const QString secret = spec.secretKey.isEmpty() ? QString() : m_secrets.cached(spec.secretKey);
    if (!spec.secretKey.isEmpty() && secret.isEmpty()) {
        failTaskSource(state, spec, sourceName, done, u"credentials missing"_s);
        return;
    }
    if (spec.type == u"local"_s) {
        startLocalTaskSource(spec, state, sourceName, done);
        return;
    }
    if (spec.type == u"caldav"_s) {
        startCalDavTaskSource(spec, state, sourceName, secret, done);
        return;
    }
    if (spec.type == u"todoist"_s) {
        startTodoistTaskSource(spec, state, sourceName, secret, done);
        return;
    }
    if (spec.type == u"vikunja"_s) {
        startVikunjaTaskSource(spec, state, sourceName, secret, done);
        return;
    }
    if (spec.type == u"ticktick"_s) {
        startTickTickTaskSource(spec, state, sourceName, secret, done);
        return;
    }
}

bool AgendaService::completeLocalTask(const AgendaTask& task, const QString& sourceName) {
    QString error;
    if (!completeTodoTxtFile(task.sourceUrl, task.lineIndex, task.rawLine, QDate::currentDate(), &error)) {
        setTasksError(sourceError(sourceName, error));
        return false;
    }
    for (qsizetype i = 0; i < m_allTasks.size(); ++i) {
        if (m_allTasks.at(i).id == task.id) {
            m_allTasks.removeAt(i);
            break;
        }
    }
    rebuildPublicTasks();
    QTimer::singleShot(0, this, [this] {
        refreshTasks();
    });
    return true;
}

bool AgendaService::completeTodoistTask(const AgendaTask& task, const QString& sourceName, const QString& secret,
    const FailureCallback& fail, const CompletionCallback& onDone) {
    QString base = task.sourceUrl.isEmpty() ? u"https://api.todoist.com/api/v1"_s : task.sourceUrl;
    while (base.endsWith(u'/'))
        base.chop(1);
    const QUrl baseUrl(base);
    if (!isValidHttpUrl(baseUrl)) {
        fail(u"invalid URL"_s);
        return false;
    }
    const QString encodedId = QString::fromLatin1(QUrl::toPercentEncoding(task.remoteId));
    const QUrl url(base + u"/tasks/"_s + encodedId + u"/close"_s);
    QHash<QByteArray, QByteArray> headers;
    headers.insert("Content-Type", "application/json");
    request("POST", url, "Bearer " + secret.toUtf8(), headers, "{}", sourceName, nullptr, onDone);
    return true;
}

bool AgendaService::completeCalDavTask(const AgendaTask& task, const QString& sourceName, const QString& secret,
    const FailureCallback& fail, const CompletionCallback& onDone) {
    if (task.href.isEmpty() || task.rawIcs.isEmpty()) {
        fail(u"task details unavailable"_s);
        return false;
    }
    const QUrl base(task.sourceUrl);
    const QUrl target = base.resolved(QUrl(task.href));
    if (!isSameOrigin(base, target)) {
        fail(u"refusing cross-origin CalDAV target"_s);
        return false;
    }
    const QString uid = task.remoteId.isEmpty() ? task.id : task.remoteId;
    const QString updated = markVTodoCompleted(task.rawIcs, QDateTime::currentDateTimeUtc(), uid);
    QHash<QByteArray, QByteArray> headers;
    headers.insert("Content-Type", "text/calendar; charset=utf-8");
    if (!task.etag.isEmpty())
        headers.insert("If-Match", task.etag.toUtf8());
    request(
        "PUT", target, authHeaderFor(task.username, secret), headers, updated.toUtf8(), sourceName, nullptr, onDone);
    return true;
}

bool AgendaService::completeVikunjaTask(const AgendaTask& task, const QString& sourceName, const QString& secret,
    const FailureCallback& fail, const CompletionCallback& onDone) {
    QString base = task.sourceUrl;
    while (base.endsWith(u'/'))
        base.chop(1);
    const QUrl baseUrl(base);
    if (!isValidHttpUrl(baseUrl)) {
        fail(u"invalid URL"_s);
        return false;
    }
    const QString encodedId = QString::fromLatin1(QUrl::toPercentEncoding(task.remoteId));
    const QUrl url(base + u"/api/v1/tasks/"_s + encodedId);
    QHash<QByteArray, QByteArray> headers;
    headers.insert("Content-Type", "application/json");
    QJsonObject payload;
    payload.insert(u"done"_s, true);
    payload.insert(u"title"_s, task.content);
    const QByteArray body = QJsonDocument(payload).toJson(QJsonDocument::Compact);
    request("POST", url, "Bearer " + secret.toUtf8(), headers, body, sourceName, nullptr, onDone);
    return true;
}

bool AgendaService::completeTickTickTask(const AgendaTask& task, const QString& sourceName, const QString& secret,
    const FailureCallback& fail, const CompletionCallback& onDone) {
    if (task.projectId.isEmpty()) {
        fail(u"task details unavailable"_s);
        return false;
    }
    QString base = task.sourceUrl.isEmpty() ? u"https://api.ticktick.com"_s : task.sourceUrl;
    while (base.endsWith(u'/'))
        base.chop(1);
    const QUrl baseUrl(base);
    if (!isValidHttpUrl(baseUrl)) {
        fail(u"invalid URL"_s);
        return false;
    }
    const QString encodedProject = QString::fromLatin1(QUrl::toPercentEncoding(task.projectId));
    const QString encodedTask = QString::fromLatin1(QUrl::toPercentEncoding(task.remoteId));
    const QUrl url(base + u"/open/v1/project/"_s + encodedProject + u"/task/"_s + encodedTask + u"/complete"_s);
    QHash<QByteArray, QByteArray> headers;
    headers.insert("Content-Type", "application/json");
    request("POST", url, "Bearer " + secret.toUtf8(), headers, "{}", sourceName, nullptr, onDone);
    return true;
}

bool AgendaService::dispatchCompletion(const AgendaTask& task, const QString& sourceName, const QString& secret,
    const FailureCallback& fail, const CompletionCallback& onDone) {
    if (task.kind == u"todoist"_s)
        return completeTodoistTask(task, sourceName, secret, fail, onDone);
    if (task.kind == u"caldav"_s)
        return completeCalDavTask(task, sourceName, secret, fail, onDone);
    if (task.kind == u"vikunja"_s)
        return completeVikunjaTask(task, sourceName, secret, fail, onDone);
    if (task.kind == u"ticktick"_s)
        return completeTickTickTask(task, sourceName, secret, fail, onDone);
    fail(u"unsupported task source"_s);
    return false;
}

bool AgendaService::completeTask(const QString& sourceId, const QString& taskId) {
    const AgendaTask* found = nullptr;
    for (const auto& candidate : std::as_const(m_allTasks)) {
        if (candidate.sourceId != sourceId)
            continue;
        if (candidate.id == taskId || candidate.id == sourceId + u':' + taskId || candidate.remoteId == taskId) {
            found = &candidate;
            break;
        }
    }
    if (!found || found->readOnly)
        return false;

    const AgendaTask task = *found;
    const QString sourceName = task.sourceName.isEmpty() ? task.sourceId : task.sourceName;
    if (task.kind == u"local"_s)
        return completeLocalTask(task, sourceName);

    if (m_pendingCompletions.contains(task.id))
        return false;
    m_pendingCompletions.insert(task.id);

    const auto fail = [this, sourceName, id = task.id](const QString& detail) {
        m_pendingCompletions.remove(id);
        setTasksError(sourceError(sourceName, detail));
    };

    const auto onDone = [this, id = task.id, fail](bool ok, const QByteArray&, const QString& error) {
        if (!ok) {
            fail(error);
            return;
        }
        m_pendingCompletions.remove(id);
        QTimer::singleShot(0, this, [this] {
            refreshTasks();
        });
    };

    if (!task.secretKey.isEmpty() && !m_secrets.isResolved(task.secretKey)) {
        const QPointer<AgendaService> self(this);
        const QString secretKey = task.secretKey;
        resolveSecretsAsync({ secretKey }, [this, self, task, sourceName, secretKey, fail, onDone] {
            if (!self)
                return;
            const QString resolved = m_secrets.cached(secretKey);
            if (resolved.isEmpty()) {
                fail(u"credentials missing"_s);
                return;
            }
            static_cast<void>(dispatchCompletion(task, sourceName, resolved, fail, onDone));
        });
        return true;
    }

    const QString secret = task.secretKey.isEmpty() ? QString() : m_secrets.cached(task.secretKey);
    if (!task.secretKey.isEmpty() && secret.isEmpty()) {
        fail(u"credentials missing"_s);
        return false;
    }
    return dispatchCompletion(task, sourceName, secret, fail, onDone);
}

bool AgendaService::addLocalTask(const QString& content, const QString& dueDate, const QString& project, int priority) {
    if (content.trimmed().isEmpty())
        return false;

    if (!m_agendaCfg)
        return false;

    if (!findLocalTaskSource())
        ensureDefaultLocalTaskSource();
    auto* const source = findLocalTaskSource();
    if (!source) {
        setTasksError(u"No local task source configured"_s);
        return false;
    }
    if (!source->enabled())
        source->set_enabled(true);

    const QString path = source->url().trimmed().isEmpty() ? defaultTodoTxtPath() : localPathFromUrl(source->url());
    QDate due;
    if (!dueDate.trimmed().isEmpty()) {
        due = parseIsoDate(dueDate);
        if (!due.isValid()) {
            setTasksError(u"Invalid due date"_s);
            return false;
        }
    }

    QString error;
    if (!addTodoTxtTask(path, content, due, project, priority, &error)) {
        setTasksError(sourceError(source->name().isEmpty() ? source->id() : source->name(), error));
        return false;
    }

    refreshTasks();
    return true;
}

bool AgendaService::setSecret(const QString& key, const QString& value) {
    const QString cleanKey = key.trimmed();
    if (cleanKey.isEmpty())
        return false;

    m_secrets.cacheValue(cleanKey, value);
    emit secretsChanged();
    const quint64 expectedRevision = m_secrets.revision(cleanKey);
    SecretStore store = m_secrets;
    const QPointer<AgendaService> self(this);
    static_cast<void>(QtConcurrent::run(m_secretPool.get(), [store, cleanKey, value, expectedRevision, self]() mutable {
        if (store.setIfUnchanged(cleanKey, value, expectedRevision))
            return;
        qCWarning(lcAgenda) << "Failed to persist secret";
        if (!self)
            return;
        QMetaObject::invokeMethod(
            self.data(),
            [self, cleanKey, expectedRevision] {
                if (!self)
                    return;
                if (!self->m_secrets.invalidateIfUnchanged(cleanKey, expectedRevision))
                    return;
                emit self->secretsChanged();
            },
            Qt::QueuedConnection);
    }));
    return true;
}

bool AgendaService::hasSecret(const QString& key) const {
    const QString cleanKey = key.trimmed();
    if (cleanKey.isEmpty())
        return false;
    if (!m_secrets.isResolved(cleanKey))
        resolveSecretsAsync({ cleanKey }, {});
    return m_secrets.hasCached(cleanKey);
}

bool AgendaService::hasCachedSecret(const QString& key) const {
    const QString cleanKey = key.trimmed();
    if (cleanKey.isEmpty())
        return false;
    return m_secrets.hasCached(cleanKey);
}

bool AgendaService::deleteSecret(const QString& key) {
    const QString cleanKey = key.trimmed();
    if (cleanKey.isEmpty())
        return false;

    m_secrets.cacheMissing(cleanKey);
    emit secretsChanged();
    const quint64 expectedRevision = m_secrets.revision(cleanKey);
    SecretStore store = m_secrets;
    const QPointer<AgendaService> self(this);
    static_cast<void>(QtConcurrent::run(m_secretPool.get(), [store, cleanKey, expectedRevision, self]() mutable {
        if (store.removeIfUnchanged(cleanKey, expectedRevision))
            return;
        qCWarning(lcAgenda) << "Failed to delete secret";
        if (!self)
            return;
        QMetaObject::invokeMethod(
            self.data(),
            [self, cleanKey, expectedRevision] {
                if (!self)
                    return;
                if (!self->m_secrets.invalidateIfUnchanged(cleanKey, expectedRevision))
                    return;
                emit self->secretsChanged();
            },
            Qt::QueuedConnection);
    }));
    return true;
}

void AgendaService::ensureDefaultLocalTaskSource() {
    if (!m_agendaCfg)
        return;

    auto* const list = m_agendaCfg->taskSources();
    for (qsizetype i = 0; i < list->count(); ++i) {
        auto* const source = list->at(i);
        if (!source)
            continue;
        const QString type = normalizedSourceType(source->type(), u"local"_s);
        if (type == u"local"_s) {
            if (!source->enabled())
                source->set_enabled(true);
            return;
        }
    }

    QVariantMap props;
    props.insert(u"enabled"_s, true);
    props.insert(u"id"_s, defaultLocalTaskSourceId());
    props.insert(u"name"_s, u"Local"_s);
    props.insert(u"type"_s, u"local"_s);
    props.insert(u"url"_s, defaultTodoTxtPath());
    static_cast<void>(list->insert(props));
}

void AgendaService::setSelectedDate(const QString& dateText) {
    const QDate date = parseIsoDate(dateText);
    if (!date.isValid())
        return;
    const QString normalized = isoDate(date);
    if (m_selectedDate == normalized)
        return;
    setSelectedDateInternal(normalized);
    rebuildPublicCalendar();
    rebuildPublicTasks();
    refreshCalendar();
}

void AgendaService::clearSelectedDate() {
    if (m_selectedDate.isEmpty())
        return;
    setSelectedDateInternal({});

    QList<AgendaEvent> cachedEvents;
    const auto specs = activeCalendarSources();
    for (const auto& spec : specs) {
        const auto it = m_calendarCache.constFind(spec.id);
        if (it == m_calendarCache.constEnd())
            continue;
        const auto maps = toMapList(it.value());
        for (const auto& map : maps)
            cachedEvents.append(eventFromMap(map));
    }
    m_calendarEventsTyped = std::move(cachedEvents);
    rebuildPublicCalendar();
    rebuildPublicTasks();
    refreshCalendar();
}

void AgendaService::shiftSelectedDate(int days) {
    QDate base = dayMode() ? parseIsoDate(m_selectedDate) : QDate::currentDate();
    if (!base.isValid())
        base = QDate::currentDate();
    setSelectedDate(isoDate(base.addDays(days)));
}

} // namespace caelestia::shell::services::agenda
