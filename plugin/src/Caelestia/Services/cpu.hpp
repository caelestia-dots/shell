#pragma once

#include <qhash.h>
#include <qlist.h>
#include <qmap.h>
#include <qqmlintegration.h>
#include <qvariantlist.h>

#include "tickingservice.hpp"

namespace caelestia::shell::services {

class CpuDevice : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString name READ name NOTIFY nameChanged)
    Q_PROPERTY(qreal percentage READ percentage NOTIFY percentageChanged)
    Q_PROPERTY(qreal temperature READ temperature NOTIFY temperatureChanged)
    Q_PROPERTY(int socket READ socket NOTIFY socketChanged)

public:
    explicit CpuDevice(QObject* parent = nullptr);

    [[nodiscard]] QString name() const;
    [[nodiscard]] qreal percentage() const;
    [[nodiscard]] qreal temperature() const;
    [[nodiscard]] int socket() const;

    void setName(QString value);
    void setPercentage(qreal value);
    void setTemperature(qreal value);
    void setSocket(int value);

signals:
    void nameChanged();
    void percentageChanged();
    void temperatureChanged();
    void socketChanged();

private:
    QString m_name;
    qreal m_percentage = 0.0;
    qreal m_temperature = 0.0;
    int m_socket = 0;
};

class Cpu : public TickingService {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QString name READ name NOTIFY nameChanged)
    Q_PROPERTY(qreal percentage READ percentage NOTIFY percentageChanged)
    Q_PROPERTY(qreal temperature READ temperature NOTIFY temperatureChanged)
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)

public:
    explicit Cpu(QObject* parent = nullptr);

    [[nodiscard]] QString name() const;
    [[nodiscard]] qreal percentage() const;
    [[nodiscard]] qreal temperature() const;
    [[nodiscard]] QVariantList devices() const;

signals:
    void nameChanged();
    void percentageChanged();
    void temperatureChanged();
    void devicesChanged();

protected:
    void tick() override;

private:
    void readNameOnce();
    void refreshPercentage();
    void refreshTemperature();
    void refreshDevicePercentages();
    void refreshDeviceTemperatures();

    [[nodiscard]] static QString cleanName(QString s);

    QString m_name;
    qreal m_percentage = 0.0;
    qreal m_temperature = 0.0;
    quint64 m_lastIdle = 0;
    quint64 m_lastTotal = 0;
    bool m_nameLoaded = false;

    QMap<int, QList<int>> m_socketCpus;
    QHash<int, int> m_cpuSockets;
    QList<CpuDevice*> m_devices;
    QHash<int, quint64> m_lastDeviceIdle;
    QHash<int, quint64> m_lastDeviceTotal;
};

} // namespace caelestia::shell::services
