#include "recorder.hpp"

#include <qloggingcategory.h>

#include <caelestia/record/record.hpp>
#include <caelestia/utils/process.hpp>

#include <functional>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

Q_LOGGING_CATEGORY(lcRecorder, "caelestia.services.recorder", QtInfoMsg)

constexpr int k_tickMs = 1000;

void runCli(const QStringList& args) {
    if (!utils::execDetached(u"caelestia"_s, QStringList{ u"record"_s } + args))
        qCWarning(lcRecorder, "Unable to run `caelestia record %s`", qUtf8Printable(args.join(u' ')));
}

} // namespace

Recorder::Recorder(QObject* parent)
    : TickingService(k_tickMs, parent)
    , m_watcher(record::statePath()) {
    QObject::connect(&m_watcher, &utils::FileWatcher::changed, this, &Recorder::refresh);

    trackProc(m_startProc, m_starting, &Recorder::startingChanged);
    trackProc(m_stopProc, m_stopping, &Recorder::stoppingChanged);

    refresh();
}

Recorder::~Recorder() {
    // QProcess emits from its destructor when still running
    m_startProc.disconnect(this);
    m_stopProc.disconnect(this);
}

bool Recorder::running() const {
    return m_running;
}

bool Recorder::starting() const {
    return m_starting;
}

bool Recorder::stopping() const {
    return m_stopping;
}

bool Recorder::paused() const {
    return m_paused;
}

qint64 Recorder::elapsed() const {
    return m_elapsed;
}

void Recorder::startRecording(bool region, bool sound) {
    if (m_starting)
        return;

    QStringList args{ u"record"_s, u"start"_s, region ? u"region"_s : u"screen"_s };
    if (sound)
        args << u"--sound"_s;
    m_startProc.start(u"caelestia"_s, args);
}

void Recorder::stopRecording() {
    if (m_stopping)
        return;

    m_stopProc.start(u"caelestia"_s, { u"record"_s, u"stop"_s });
}

void Recorder::togglePause() {
    runCli({ u"toggle-pause"_s });
}

void Recorder::tick() {
    refresh();
}

void Recorder::refresh() {
    const auto state = record::state();
    const auto elapsed = state.elapsedMs / k_tickMs;

    // Tick just after each second boundary
    applyInterval(k_tickMs - static_cast<int>(state.elapsedMs % k_tickMs));

    if (state.running != m_running) {
        m_running = state.running;
        emit runningChanged();
    }
    if (state.paused != m_paused) {
        m_paused = state.paused;
        emit pausedChanged();
    }
    if (elapsed != m_elapsed) {
        m_elapsed = elapsed;
        emit elapsedChanged();
    }
}

void Recorder::trackProc(QProcess& proc, bool& active, void (Recorder::*changed)()) {
    utils::isolateProcess(proc);

    QObject::connect(&proc, &QProcess::stateChanged, this, [this, &active, changed](QProcess::ProcessState state) {
        const bool nowActive = state != QProcess::NotRunning;
        if (nowActive == active)
            return;

        active = nowActive;
        if (!nowActive)
            refresh();
        emit std::invoke(changed, this);
    });
    QObject::connect(&proc, &QProcess::errorOccurred, this, [&proc](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            qCWarning(lcRecorder, "Unable to run `caelestia %s`", qUtf8Printable(proc.arguments().join(u' ')));
    });
    QObject::connect(&proc, &QProcess::finished, this, [&proc](int exitCode, QProcess::ExitStatus exitStatus) {
        if (exitStatus != QProcess::NormalExit || exitCode != 0)
            qCWarning(lcRecorder, "`caelestia %s` failed with exit code %d",
                qUtf8Printable(proc.arguments().join(u' ')), exitCode);
    });
}

} // namespace caelestia::shell::services
