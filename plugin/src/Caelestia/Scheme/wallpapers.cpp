#include "wallpapers.hpp"

#include <qfileinfo.h>
#include <qloggingcategory.h>
#include <qrandom.h>

#include <caelestia/config/config.hpp>
#include <caelestia/wallpaper/wallpaper.hpp>

#include <exception>

#include "config/libconfig.hpp"

namespace caelestia::shell::scheme {

namespace {

Q_LOGGING_CATEGORY(lcWallpapers, "caelestia.scheme.wallpapers", QtInfoMsg)

QString wallpaperDir() {
    return config::LibConfig::instance()->wallpapersDir();
}

} // namespace

Wallpapers::Wallpapers(QObject* parent)
    : QObject(parent)
    , m_watcher(wallpaper::statePath())
    , m_model(new models::FileSystemModel(this)) {
    m_model->setRecursive(true);
    m_model->setFilter(models::FileSystemModel::Filter::Images | models::FileSystemModel::Filter::Videos);
    m_model->setPath(wallpaperDir());
    connect(config::LibConfig::instance(), &config::LibConfig::wallpapersDirChanged, this, [this] {
        m_model->setPath(wallpaperDir());
    });

    connect(&m_watcher, &utils::FileWatcher::changed, this, &Wallpapers::loadState);

    loadState();
}

Wallpapers* Wallpapers::instance() {
    static Wallpapers s_instance;
    return &s_instance;
}

Wallpapers* Wallpapers::create(QQmlEngine* engine, QJSEngine* jsEngine) {
    Q_UNUSED(engine);
    Q_UNUSED(jsEngine);

    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

bool Wallpapers::committed() const {
    return m_committed;
}

QString Wallpapers::current() const {
    return m_current;
}

QString Wallpapers::currentCommitted() const {
    return m_currentCommitted;
}

QList<QColor> Wallpapers::colours() const {
    return m_analysis.colours;
}

const media::Analysis& Wallpapers::analysis() const {
    return m_analysis;
}

models::FileSystemModel* Wallpapers::model() const {
    return m_model;
}

void Wallpapers::commit() {
    if (m_committed)
        return;

    const auto path = QFileInfo(m_current).absoluteFilePath();
    wallpaper::set(path, ::caelestia::config::Config::instance().scheme().smart())
        .onFailed(this, [](const std::exception& e) {
            qCWarning(lcWallpapers) << "Failed to set wallpaper:" << e.what();
        });

    // set() writes the path synchronously, before applying the theme.
    bool ok = false;
    if (wallpaper::currentWallpaper(&ok) == path && ok)
        applyState(path, true);
}

void Wallpapers::reset() {
    if (!m_committed)
        applyState(wallpaper::currentWallpaper(), true);
}

void Wallpapers::setRandom(bool commit) {
    if (m_model->rowCount() == 0)
        return;

    const auto index = m_model->index(QRandomGenerator::global()->bounded(m_model->rowCount()), 0);
    applyState(m_model->data(index, Qt::UserRole).value<models::FileSystemEntry*>()->path(), false);

    if (commit)
        this->commit();
}

void Wallpapers::setWallpaper(const QString& path, bool commit) {
    applyState(path, false);

    if (commit)
        this->commit();
}

QString Wallpapers::defaultWallpaper() {
    return wallpaper::defaultWallpaper();
}

QString Wallpapers::categoryFor(const models::FileSystemEntry* entry) {
    auto category = entry->parentDir().mid(wallpaperDir().size() + 1);
    if (const auto idx = category.indexOf(u'/'); idx != -1)
        return category.mid(0, idx);
    return category;
}

void Wallpapers::loadState() {
    const auto path = wallpaper::currentWallpaper();
    if (path != m_currentCommitted)
        applyState(path, true);
}

void Wallpapers::applyState(const QString& path, bool committed) {
    if (m_current != path) {
        m_current = path;
        emit currentChanged();

        media::analyseForPath(path).then(this, [this, path, committed](const media::Analysis& analysis) {
            if (path != m_current)
                return;

            const auto oldColours = m_analysis.colours;
            m_analysis = analysis;

            if (oldColours != m_analysis.colours)
                emit coloursChanged();
            emit analysisDone(committed);
        });
    }

    if (committed && m_currentCommitted != path) {
        m_currentCommitted = path;
        emit currentCommittedChanged();
    }

    if (committed != m_committed) {
        m_committed = committed;
        emit committedChanged();
    }
}

} // namespace caelestia::shell::scheme
