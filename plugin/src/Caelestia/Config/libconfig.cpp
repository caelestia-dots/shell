#include "libconfig.hpp"

#include <caelestia/config/config.hpp>
#include <caelestia/utils/filewatcher.hpp>

namespace caelestia::shell::config {

namespace {

template <typename T> bool assign(T& member, const T& value) {
    if (member == value)
        return false;
    member = value;
    return true;
}

} // namespace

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

bool LibConfig::smartMode() const {
    return m_smartMode;
}

void LibConfig::setSmartMode(bool enabled) {
    const auto& scheme = caelestia::config::Config::instance().scheme();
    auto opts = scheme.smart();
    opts.mode = enabled;
    scheme.setSmart(opts);
    update();
}

bool LibConfig::smartFlavour() const {
    return m_smartFlavour;
}

void LibConfig::setSmartFlavour(bool enabled) {
    const auto& scheme = caelestia::config::Config::instance().scheme();
    auto opts = scheme.smart();
    opts.flavour = enabled;
    scheme.setSmart(opts);
    update();
}

void LibConfig::update() {
    const auto& config = caelestia::config::Config::instance();

    if (assign(m_wallpapersDir, config.paths().wallpapersDir()))
        emit wallpapersDirChanged();
    if (assign(m_recordingsDir, config.paths().recordingsDir()))
        emit recordingsDirChanged();
    const auto smart = config.scheme().smart();
    if (assign(m_smartMode, smart.mode))
        emit smartModeChanged();
    if (assign(m_smartFlavour, smart.flavour))
        emit smartFlavourChanged();
}

} // namespace caelestia::shell::config
