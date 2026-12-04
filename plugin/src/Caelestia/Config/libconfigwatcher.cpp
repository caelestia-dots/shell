#include "libconfigwatcher.hpp"

#include <caelestia/config/config.hpp>

namespace caelestia::shell::config {

LibConfigWatcher::LibConfigWatcher(QObject* parent)
    : QObject(parent) {
    caelestia::config::Config::instance().watch();
}

} // namespace caelestia::shell::config
