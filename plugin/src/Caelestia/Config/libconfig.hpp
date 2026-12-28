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
    Q_PROPERTY(bool smartMode READ smartMode WRITE setSmartMode NOTIFY smartModeChanged)
    Q_PROPERTY(bool smartFlavour READ smartFlavour WRITE setSmartFlavour NOTIFY smartFlavourChanged)

public:
    static LibConfig* instance();
    static LibConfig* create(QQmlEngine* engine, QJSEngine* jsEngine);

    [[nodiscard]] QString wallpapersDir() const;
    [[nodiscard]] QString recordingsDir() const;

    [[nodiscard]] bool smartMode() const;
    void setSmartMode(bool enabled);

    [[nodiscard]] bool smartFlavour() const;
    void setSmartFlavour(bool enabled);

signals:
    void wallpapersDirChanged();
    void recordingsDirChanged();
    void smartModeChanged();
    void smartFlavourChanged();

private:
    explicit LibConfig(QObject* parent = nullptr);

    QString m_wallpapersDir;
    QString m_recordingsDir;
    bool m_smartMode = true;
    bool m_smartFlavour = true;

    void update();
};

} // namespace caelestia::shell::config
