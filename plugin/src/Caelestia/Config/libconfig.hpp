#pragma once

#include <qjsengine.h>
#include <qobject.h>
#include <qqmlengine.h>
#include <qqmlintegration.h>
#include <qstring.h>

namespace caelestia::shell::config {

// Keeps the lib's cached config in sync with its file
class LibConfig : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString wallpapersDir READ wallpapersDir NOTIFY wallpapersDirChanged)
    Q_PROPERTY(QString recordingsDir READ recordingsDir NOTIFY recordingsDirChanged)

public:
    static LibConfig* instance();
    static LibConfig* create(QQmlEngine* engine, QJSEngine* jsEngine);

    [[nodiscard]] QString wallpapersDir() const;
    [[nodiscard]] QString recordingsDir() const;

signals:
    void wallpapersDirChanged();
    void recordingsDirChanged();

private:
    explicit LibConfig(QObject* parent = nullptr);

    QString m_wallpapersDir;
    QString m_recordingsDir;

    void update();
};

} // namespace caelestia::shell::config
