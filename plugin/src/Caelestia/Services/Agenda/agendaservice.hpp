#pragma once

#include <qhash.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qnetworkaccessmanager.h>
#include <qnetworkreply.h>
#include <qobject.h>
#include <qpointer.h>
#include <qqmlintegration.h>
#include <qset.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qtimer.h>
#include <qurl.h>
#include <qvariantlist.h>

#include <functional>
#include <memory>

#include "agendatypes.hpp"
#include "secretstore.hpp"

class QThreadPool;

namespace caelestia::shell::config {

class AgendaConfig;
class AgendaTaskSource;

} // namespace caelestia::shell::config

namespace caelestia::shell::services::agenda {

class AgendaService : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QVariantList calendarEvents READ calendarEvents NOTIFY calendarEventsChanged)
    Q_PROPERTY(QVariantList calendarSections READ calendarSections NOTIFY calendarSectionsChanged)
    Q_PROPERTY(QVariantList tasks READ tasks NOTIFY tasksChanged)
    Q_PROPERTY(QVariantList taskSections READ taskSections NOTIFY taskSectionsChanged)
    Q_PROPERTY(QString selectedDate READ selectedDate NOTIFY selectedDateChanged)
    Q_PROPERTY(bool dayMode READ dayMode NOTIFY dayModeChanged)
    Q_PROPERTY(bool loadingCalendar READ loadingCalendar NOTIFY loadingCalendarChanged)
    Q_PROPERTY(bool loadingTasks READ loadingTasks NOTIFY loadingTasksChanged)
    Q_PROPERTY(bool calendarStale READ calendarStale NOTIFY calendarStaleChanged)
    Q_PROPERTY(bool tasksStale READ tasksStale NOTIFY tasksStaleChanged)
    Q_PROPERTY(QString calendarError READ calendarError NOTIFY calendarErrorChanged)
    Q_PROPERTY(QString tasksError READ tasksError NOTIFY tasksErrorChanged)
    Q_PROPERTY(bool hasCalendarSources READ hasCalendarSources NOTIFY sourcesChanged)
    Q_PROPERTY(bool hasTaskSources READ hasTaskSources NOTIFY sourcesChanged)
    Q_PROPERTY(bool hasLocalTaskSource READ hasLocalTaskSource NOTIFY sourcesChanged)

public:
    explicit AgendaService(QObject* parent = nullptr);
    ~AgendaService() override;

    [[nodiscard]] QVariantList calendarEvents() const;
    [[nodiscard]] QVariantList calendarSections() const;
    [[nodiscard]] QVariantList tasks() const;
    [[nodiscard]] QVariantList taskSections() const;
    [[nodiscard]] QString selectedDate() const;
    [[nodiscard]] bool dayMode() const;
    [[nodiscard]] bool loadingCalendar() const;
    [[nodiscard]] bool loadingTasks() const;
    [[nodiscard]] bool calendarStale() const;
    [[nodiscard]] bool tasksStale() const;
    [[nodiscard]] QString calendarError() const;
    [[nodiscard]] QString tasksError() const;
    [[nodiscard]] bool hasCalendarSources() const;
    [[nodiscard]] bool hasTaskSources() const;
    [[nodiscard]] bool hasLocalTaskSource() const;

    Q_INVOKABLE void refreshAll();
    Q_INVOKABLE void refreshCalendar();
    Q_INVOKABLE void refreshTasks();

    Q_INVOKABLE void setSelectedDate(const QString& dateText);
    Q_INVOKABLE void clearSelectedDate();
    Q_INVOKABLE void shiftSelectedDate(int days);

    Q_INVOKABLE bool completeTask(const QString& sourceId, const QString& taskId);
    Q_INVOKABLE bool addLocalTask(
        const QString& content, const QString& dueDate = {}, const QString& project = {}, int priority = 1);

    Q_INVOKABLE bool setSecret(const QString& key, const QString& value);
    Q_INVOKABLE [[nodiscard]] bool hasSecret(const QString& key) const;
    Q_INVOKABLE [[nodiscard]] bool hasCachedSecret(const QString& key) const;
    Q_INVOKABLE bool deleteSecret(const QString& key);

    Q_INVOKABLE void ensureDefaultLocalTaskSource();

signals:
    void calendarEventsChanged();
    void calendarSectionsChanged();
    void tasksChanged();
    void taskSectionsChanged();
    void selectedDateChanged();
    void dayModeChanged();
    void loadingCalendarChanged();
    void loadingTasksChanged();
    void calendarStaleChanged();
    void tasksStaleChanged();
    void calendarErrorChanged();
    void tasksErrorChanged();
    void sourcesChanged();
    void secretsChanged();

private:
    struct CalendarSourceSpec {
        QString id;
        QString name;
        QString type;
        QString url;
        QString username;
        QString color;
        QString secretKey;
    };

    struct TaskSourceSpec {
        QString id;
        QString name;
        QString type;
        QString url;
        QString username;
        QStringList readOnlyProjects;
        QString secretKey;
    };

    struct CalendarRefreshState {
        int generation = 0;
        int remaining = 0;
        bool hadFailure = false;
        bool isDayMode = false;
        QDateTime rangeStart;
        QDateTime rangeEnd;
        QList<CalendarSourceSpec> sources;
        QHash<QString, QList<AgendaEvent>> results;
        QSet<QString> failed;
        QStringList errors;
    };

    struct TaskRefreshState {
        int generation = 0;
        int remaining = 0;
        bool hadFailure = false;
        QList<TaskSourceSpec> sources;
        QHash<QString, QList<AgendaTask>> results;
        QSet<QString> failed;
        QStringList errors;
    };

    struct PaginationState {
        QUrl baseUrl;
        QString path;
        QByteArray auth;
        QString sourceName;
        QList<QPointer<QNetworkReply>>* replies = nullptr;
        QJsonArray items;
        int pages = 0;
        int generation = 0;
        std::function<void(bool ok, const QJsonArray& items, const QString& error)> callback;
    };

    struct VikunjaPaginationState {
        QString endpoint;
        QByteArray auth;
        QString sourceName;
        QString listKey;
        QList<QPointer<QNetworkReply>>* replies = nullptr;
        QJsonArray items;
        int page = 1;
        int generation = 0;
        std::function<void(bool ok, const QJsonArray& items, const QString& error)> callback;
    };

    struct TickTickProjectEntry {
        QString id;
        QString name;
    };

    struct TickTickFetchState {
        TaskSourceSpec spec;
        QString base;
        QString sourceName;
        QByteArray auth;
        QList<QPointer<QNetworkReply>>* replies = nullptr;
        int generation = 0;
        QList<TickTickProjectEntry> projects;
        QList<AgendaTask> allTasks;
        int failures = 0;
        int successes = 0;
        QString lastError;
        std::function<void(bool ok, const QList<AgendaTask>& tasks, const QString& error)> callback;
    };

    void connectConfig();
    void reconnectSourceSignals();
    void onConfigChanged();
    void onSourcesChanged();
    void scheduleRefresh();
    void updateTimer();
    void updateSourceFlags();

    [[nodiscard]] static bool showAgenda();
    [[nodiscard]] bool showCalendar() const;
    [[nodiscard]] bool showTasks() const;
    [[nodiscard]] bool timerShouldRun() const;
    [[nodiscard]] int calendarDays() const;
    [[nodiscard]] int taskDays() const;
    [[nodiscard]] QList<CalendarSourceSpec> activeCalendarSources() const;
    [[nodiscard]] QList<TaskSourceSpec> activeTaskSources() const;
    [[nodiscard]] QString defaultLocalTaskSourceId() const;
    [[nodiscard]] config::AgendaTaskSource* findLocalTaskSource() const;

    void loadCache();
    void saveCache() const;
    void rebuildFromCache();

    void prefetchConfiguredSecrets();
    void resolveSecretsAsync(const QStringList& keys, const std::function<void()>& done) const;
    void dispatchCalendarRefresh(const QList<CalendarSourceSpec>& specs);
    void dispatchTaskRefresh(const QList<TaskSourceSpec>& specs);
    void startCalendarSource(const CalendarSourceSpec& spec, const std::shared_ptr<CalendarRefreshState>& state,
        const std::function<void()>& done);
    static void failCalendarSource(const std::shared_ptr<CalendarRefreshState>& state, const CalendarSourceSpec& spec,
        const QString& sourceName, const std::function<void()>& done, const QString& detail);
    static void succeedCalendarSource(const std::shared_ptr<CalendarRefreshState>& state,
        const CalendarSourceSpec& spec, const std::function<void()>& done, QList<AgendaEvent> events);
    static void enrichCalendarEvents(const CalendarSourceSpec& spec, QList<AgendaEvent>& events);
    void startCalDavCalendarSource(const CalendarSourceSpec& spec, const std::shared_ptr<CalendarRefreshState>& state,
        const QString& sourceName, const QString& secret, const std::function<void()>& done);
    void startRemoteCalendarSource(const CalendarSourceSpec& spec, const std::shared_ptr<CalendarRefreshState>& state,
        const QString& sourceName, const QString& secret, const std::function<void()>& done);
    static void startLocalCalendarSource(const CalendarSourceSpec& spec,
        const std::shared_ptr<CalendarRefreshState>& state, const QString& sourceName,
        const std::function<void()>& done);

    void startTaskSource(
        const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state, const std::function<void()>& done);
    static void failTaskSource(const std::shared_ptr<TaskRefreshState>& state, const TaskSourceSpec& spec,
        const QString& sourceName, const std::function<void()>& done, const QString& detail);
    static void succeedTaskSource(const std::shared_ptr<TaskRefreshState>& state, const TaskSourceSpec& spec,
        const std::function<void()>& done, QList<AgendaTask> tasks);
    static void enrichTasks(const TaskSourceSpec& spec, QList<AgendaTask>& tasks);
    static void startLocalTaskSource(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
        const QString& sourceName, const std::function<void()>& done);
    void startCalDavTaskSource(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
        const QString& sourceName, const QString& secret, const std::function<void()>& done);
    void startTodoistTaskSource(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
        const QString& sourceName, const QString& secret, const std::function<void()>& done);
    void fetchTodoistTasks(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
        const QString& base, const QUrl& baseUrl, const QString& sourceName, const QByteArray& auth,
        const std::function<void()>& done, const QHash<QString, QString>& projects);
    void startVikunjaTaskSource(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
        const QString& sourceName, const QString& secret, const std::function<void()>& done);
    void fetchVikunjaTasks(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
        const QString& base, const QString& sourceName, const QByteArray& auth, const std::function<void()>& done,
        const QHash<QString, QString>& projects);
    void startTickTickTaskSource(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
        const QString& sourceName, const QString& secret, const std::function<void()>& done);
    void startTickTickProjectsFetch(const TaskSourceSpec& spec, const std::shared_ptr<TaskRefreshState>& state,
        const QString& base, const QString& sourceName, const QByteArray& auth, const std::function<void()>& done,
        const QJsonDocument& projectsDoc);
    static QList<TickTickProjectEntry> parseTickTickProjectEntries(const QJsonArray& projectsArray);
    void onCalendarSourceDone(const std::shared_ptr<CalendarRefreshState>& state);
    void onTaskSourceDone(const std::shared_ptr<TaskRefreshState>& state);
    void finalizeCalendar(const std::shared_ptr<CalendarRefreshState>& state);
    void finalizeTasks(const std::shared_ptr<TaskRefreshState>& state);

    void request(const QByteArray& method, const QUrl& url, const QByteArray& auth,
        const QHash<QByteArray, QByteArray>& headers, const QByteArray& body, const QString& sourceName,
        QList<QPointer<QNetworkReply>>* replies,
        const std::function<void(bool ok, const QByteArray& data, const QString& error)>& callback);
    void getJson(const QUrl& url, const QByteArray& auth, const QString& sourceName,
        QList<QPointer<QNetworkReply>>* replies,
        const std::function<void(bool ok, const QJsonDocument& doc, const QString& error)>& callback);
    void fetchPaginated(const QUrl& baseUrl, const QString& path, const QByteArray& auth, const QString& sourceName,
        QList<QPointer<QNetworkReply>>* replies,
        const std::function<void(bool ok, const QJsonArray& items, const QString& error)>& callback);
    void fetchPaginatedPage(const std::shared_ptr<PaginationState>& state, const QString& cursor);
    void fetchVikunjaPage(const std::shared_ptr<VikunjaPaginationState>& state);
    void fetchTickTickProject(const std::shared_ptr<TickTickFetchState>& state, qsizetype index);
    static void finishTickTickFetch(const std::shared_ptr<TickTickFetchState>& state);
    static void appendTickTickProjectTasks(const std::shared_ptr<TickTickFetchState>& state,
        const TickTickProjectEntry& entry, const QJsonDocument& dataDoc);
    void applyTickTickProjectResult(const std::shared_ptr<TickTickFetchState>& state, const TickTickProjectEntry& entry,
        qsizetype index, bool dataOk, const QJsonDocument& dataDoc, const QString& dataError);

    using CompletionCallback = std::function<void(bool ok, const QByteArray& data, const QString& error)>;
    using FailureCallback = std::function<void(const QString& detail)>;
    [[nodiscard]] bool completeLocalTask(const AgendaTask& task, const QString& sourceName);
    [[nodiscard]] bool completeTodoistTask(const AgendaTask& task, const QString& sourceName, const QString& secret,
        const FailureCallback& fail, const CompletionCallback& onDone);
    [[nodiscard]] bool completeCalDavTask(const AgendaTask& task, const QString& sourceName, const QString& secret,
        const FailureCallback& fail, const CompletionCallback& onDone);
    [[nodiscard]] bool completeVikunjaTask(const AgendaTask& task, const QString& sourceName, const QString& secret,
        const FailureCallback& fail, const CompletionCallback& onDone);
    [[nodiscard]] bool completeTickTickTask(const AgendaTask& task, const QString& sourceName, const QString& secret,
        const FailureCallback& fail, const CompletionCallback& onDone);
    [[nodiscard]] bool dispatchCompletion(const AgendaTask& task, const QString& sourceName, const QString& secret,
        const FailureCallback& fail, const CompletionCallback& onDone);

    static void abortReplies(QList<QPointer<QNetworkReply>>& replies);

    void rebuildPublicCalendar();
    void rebuildPublicTasks();
    [[nodiscard]] QList<AgendaEvent> visibleCalendarEvents(const QList<AgendaEvent>& events) const;
    [[nodiscard]] QList<AgendaTask> visibleTasks(const QList<AgendaTask>& allTasks) const;

    void setCalendarEvents(const QVariantList& value);
    void setCalendarSections(const QVariantList& value);
    void setTasks(const QVariantList& value);
    void setTaskSections(const QVariantList& value);
    void setSelectedDateInternal(const QString& value);
    void setLoadingCalendar(bool value);
    void setLoadingTasks(bool value);
    void setCalendarStale(bool value);
    void setTasksStale(bool value);
    void setCalendarError(const QString& value);
    void setTasksError(const QString& value);

    config::AgendaConfig* m_agendaCfg = nullptr;
    QNetworkAccessManager* m_nam;
    SecretStore m_secrets;
    QTimer* m_refreshTimer;
    QTimer* m_configDebounce;
    std::unique_ptr<QThreadPool> m_secretPool;
    QList<QMetaObject::Connection> m_sourceConnections;

    QList<QPointer<QNetworkReply>> m_calendarReplies;
    QList<QPointer<QNetworkReply>> m_taskReplies;
    QSet<QString> m_pendingCompletions;
    int m_calendarGeneration = 0;
    int m_taskGeneration = 0;

    QVariantList m_calendarEvents;
    QVariantList m_calendarSections;
    QVariantList m_tasks;
    QVariantList m_taskSections;
    QList<AgendaEvent> m_calendarEventsTyped;
    QList<AgendaTask> m_allTasks;
    QHash<QString, QVariantList> m_calendarCache;
    QHash<QString, QVariantList> m_taskCache;

    QString m_selectedDate;
    bool m_loadingCalendar = false;
    bool m_loadingTasks = false;
    bool m_calendarStale = false;
    bool m_tasksStale = false;
    QString m_calendarError;
    QString m_tasksError;
    bool m_hasCalendarSources = false;
    bool m_hasTaskSources = false;
    bool m_hasLocalTaskSource = false;
};

} // namespace caelestia::shell::services::agenda
