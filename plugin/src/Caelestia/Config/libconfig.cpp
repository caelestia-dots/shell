#include "libconfig.hpp"

#include <caelestia/config/config.hpp>
#include <caelestia/utils/filewatcher.hpp>

namespace caelestia::shell::config {

LibConfig::LibConfig(QObject* parent)
    : QObject(parent) {
    connect(&caelestia::config::Config::instance().watch(), &utils::FileWatcher::changed, this, &LibConfig::update);
    update();
}

LibConfig* LibConfig::instance() {
    static LibConfig s_instance;
    return &s_instance;
}

LibConfig* LibConfig::create(QQmlEngine* engine, QJSEngine* jsEngine) {
    Q_UNUSED(engine);
    Q_UNUSED(jsEngine);

    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

QString LibConfig::wallpapersDir() const {
    return m_wallpapersDir;
}

QString LibConfig::recordingsDir() const {
    return m_recordingsDir;
}

void LibConfig::update() {
    const auto& paths = caelestia::config::Config::instance().paths();

    if (const auto dir = paths.wallpapersDir(); m_wallpapersDir != dir) {
        m_wallpapersDir = dir;
        emit wallpapersDirChanged();
    }

    if (const auto dir = paths.recordingsDir(); m_recordingsDir != dir) {
        m_recordingsDir = dir;
        emit recordingsDirChanged();
    }
}

} // namespace caelestia::shell::config
