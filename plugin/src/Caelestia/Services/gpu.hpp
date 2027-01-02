#pragma once

#include <qlist.h>
#include <qprocess.h>
#include <qqmlintegration.h>
#include <qstringlist.h>
#include <qvariantlist.h>

#include "config/enums.hpp"
#include "tickingservice.hpp"

namespace caelestia::shell::services {

using GpuType = config::GpuType::Enum;

class GpuDevice : public QObject {
    Q_OBJECT

    Q_PROPERTY(caelestia::shell::config::GpuType::Enum type READ type NOTIFY typeChanged)
    Q_PROPERTY(QString name READ name NOTIFY nameChanged)
    Q_PROPERTY(bool detecting READ detecting NOTIFY detectingChanged)
    Q_PROPERTY(qreal percentage READ percentage NOTIFY percentageChanged)
    Q_PROPERTY(qreal temperature READ temperature NOTIFY temperatureChanged)

public:
    explicit GpuDevice(QObject* parent = nullptr);

    [[nodiscard]] GpuType type() const;
    [[nodiscard]] QString name() const;
    [[nodiscard]] bool detecting() const;
    [[nodiscard]] qreal percentage() const;
    [[nodiscard]] qreal temperature() const;
    [[nodiscard]] QString key() const;

    void setType(GpuType value);
    void setName(QString value);
    void setDetecting(bool value);
    void setPercentage(qreal value);
    void setTemperature(qreal value);
    void setKey(QString value);

signals:
    void typeChanged();
    void nameChanged();
    void detectingChanged();
    void percentageChanged();
    void temperatureChanged();

private:
    QString m_key;
    GpuType m_type = GpuType::Generic;
    QString m_name;
    bool m_detecting = false;
    qreal m_percentage = 0.0;
    qreal m_temperature = 0.0;
};

class Gpu : public TickingService {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(caelestia::shell::config::GpuType::Enum type READ type NOTIFY typeChanged)
    Q_PROPERTY(QString name READ name NOTIFY nameChanged)
    Q_PROPERTY(bool detecting READ detecting NOTIFY detectingChanged)
    Q_PROPERTY(qreal percentage READ percentage NOTIFY percentageChanged)
    Q_PROPERTY(qreal temperature READ temperature NOTIFY temperatureChanged)
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)

public:
    explicit Gpu(QObject* parent = nullptr);

    [[nodiscard]] GpuType type() const;
    [[nodiscard]] QString name() const;
    [[nodiscard]] bool detecting() const;
    [[nodiscard]] qreal percentage() const;
    [[nodiscard]] qreal temperature() const;
    [[nodiscard]] QVariantList devices() const;

signals:
    void typeChanged();
    void nameChanged();
    void detectingChanged();
    void percentageChanged();
    void temperatureChanged();
    void devicesChanged();

protected:
    void tick() override;

private:
    // Applies the user override, or probes for the type when it is Auto. Supersedes any
    // chain still in flight and drops the old name until the new source answers.
    void resolveGpu();
    void resolveNvtop();

    // One past the last name source the running chain may advance to
    [[nodiscard]] int probeEnd() const;

    void tryNameSource(int index, int generation);
    void finishNameSource(int index, int generation, QString name);

    void readGenericUsage();
    void startNvidiaUsage();
    void readGpuTemperature();
    void resetUsage();

    void startNvtopUsage(int generation);
    void applyNvtopSnapshot(const QByteArray& out);
    void updateLegacyFromDevices();
    void clearDevices();
    void syncLegacyDevice();

    // Runs a one-shot process, delivering its stdout to callback exactly once (empty
    // output if it fails, crashes or never starts), then tears the process down.
    void runProcess(const QString& program, const QStringList& args, std::function<void(const QByteArray&)> callback);

    void setType(GpuType value);
    void setName(QString value);
    void setDetecting(bool value);

    // The config override, Auto meaning "resolve by probing". Read only to decide
    // whether to probe and which name sources apply; never exposed.
    GpuType m_userType = GpuType::Auto;
    GpuType m_type = GpuType::None;
    // The raw device name, empty while detecting and when there is no GPU to name
    QString m_name;
    bool m_detecting = false;
    qreal m_percentage = 0.0;
    qreal m_temperature = 0.0;

    // /sys/class/drm card busy files, enumerated once at construction (the card
    // set is static at runtime) and reused by resolution and the tick path.
    QStringList m_busyFiles;

    QList<GpuDevice*> m_devices;
    bool m_nvtopAvailable = false;
    bool m_nvtopQuerying = false;

    // Bumped per resolution so callbacks from a superseded probe are dropped
    int m_generation = 0;
    bool m_nvidiaQuerying = false;
};

} // namespace caelestia::shell::services
