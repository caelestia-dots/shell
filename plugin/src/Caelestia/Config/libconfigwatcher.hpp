#pragma once

#include <qobject.h>
#include <qqmlintegration.h>

namespace caelestia::shell::config {

// Keeps the lib's cached config in sync with its file
class LibConfigWatcher : public QObject {
    Q_OBJECT
    QML_ELEMENT

public:
    explicit LibConfigWatcher(QObject* parent = nullptr);
};

} // namespace caelestia::shell::config
