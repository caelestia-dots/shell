#include "tickingservice.hpp"

#include <qloggingcategory.h>

#include "config/rootnodes.hpp"

namespace caelestia::shell::services {

namespace {

Q_LOGGING_CATEGORY(lcTickingService, "caelestia.services.tickingservice", QtInfoMsg)

QBindable<int> defaultBindableInterval() {
    return QBindable<int>(config::ConfigSingleton::instance()->dashboard(), "resourceUpdateInterval");
}

} // namespace

TickingService::TickingService(QObject* parent)
    : TickingService(defaultBindableInterval(), parent) {}

TickingService::TickingService(int interval, QObject* parent)
    : Service(parent)
    , m_timer(new QTimer(this))
    , m_interval(interval) {
    m_timer->setSingleShot(false);
    QObject::connect(m_timer, &QTimer::timeout, this, [this] {
        tick();
    });
}

TickingService::TickingService(QBindable<int> interval, QObject* parent)
    : TickingService(interval.value(), parent) {
    if (!interval.isValid())
        qCFatal(lcTickingService) << "Invalid interval bindable";

    m_intervalNotifier = interval.addNotifier([this, interval] {
        applyInterval(interval.value());
    });
}

int TickingService::updateInterval() const {
    return m_interval;
}

void TickingService::start() {
    m_running = true;
    if (m_interval > 0)
        m_timer->start(m_interval);

    tick();
}

void TickingService::stop() {
    m_running = false;
    m_timer->stop();
}

void TickingService::applyInterval(int ms) {
    if (ms <= 0 || ms == m_interval)
        return;

    m_interval = ms;
    if (m_running)
        m_timer->start(m_interval);

    emit updateIntervalChanged();
}

} // namespace caelestia::shell::services
