#pragma once

#include <qproperty.h>
#include <qtimer.h>

#include "service.hpp"

namespace caelestia::shell::services {

class TickingService : public Service {
    Q_OBJECT

    Q_PROPERTY(int updateInterval READ updateInterval NOTIFY updateIntervalChanged)

public:
    explicit TickingService(QObject* parent = nullptr);
    explicit TickingService(int interval, QObject* parent = nullptr);
    explicit TickingService(QBindable<int> interval, QObject* parent = nullptr);

    [[nodiscard]] int updateInterval() const;

signals:
    void updateIntervalChanged();

protected:
    virtual void tick() = 0;

    void applyInterval(int ms);

private:
    void start() final;
    void stop() final;

    QTimer* m_timer;
    int m_interval;
    bool m_running = false;
    QPropertyNotifier m_intervalNotifier;
};

} // namespace caelestia::shell::services
