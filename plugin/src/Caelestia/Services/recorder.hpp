#pragma once

#include <qprocess.h>
#include <qqmlintegration.h>

#include <caelestia/utils/filewatcher.hpp>

#include "tickingservice.hpp"

namespace caelestia::shell::services {

class Recorder : public TickingService {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    Q_PROPERTY(bool starting READ starting NOTIFY startingChanged)
    Q_PROPERTY(bool stopping READ stopping NOTIFY stoppingChanged)
    Q_PROPERTY(bool paused READ paused NOTIFY pausedChanged)
    Q_PROPERTY(qint64 elapsed READ elapsed NOTIFY elapsedChanged)

public:
    explicit Recorder(QObject* parent = nullptr);
    ~Recorder() override;

    [[nodiscard]] bool running() const;
    [[nodiscard]] bool starting() const;
    [[nodiscard]] bool stopping() const;
    [[nodiscard]] bool paused() const;
    [[nodiscard]] qint64 elapsed() const;

    Q_INVOKABLE void startRecording(bool region = false, bool sound = false);
    Q_INVOKABLE void stopRecording();
    Q_INVOKABLE static void togglePause();

signals:
    void runningChanged();
    void startingChanged();
    void stoppingChanged();
    void pausedChanged();
    void elapsedChanged();

protected:
    void tick() override;

private:
    void refresh();
    void trackProc(QProcess& proc, bool& active, void (Recorder::*changed)());

    utils::FileWatcher m_watcher;
    QProcess m_startProc;
    QProcess m_stopProc;
    bool m_running = false;
    bool m_starting = false;
    bool m_stopping = false;
    bool m_paused = false;
    qint64 m_elapsed = 0;
};

} // namespace caelestia::shell::services
