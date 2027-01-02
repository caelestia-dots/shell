#include "gpu.hpp"

#include <qdir.h>
#include <qdiriterator.h>
#include <qfile.h>
#include <qhash.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qregularexpression.h>
#include <qstandardpaths.h>

#include <array>
#include <cmath>
#include <utility>

#include "config/rootnodes.hpp"
#include "config/serviceconfig.hpp"
#include "sensorslib.hpp"

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

QStringList gpuBusyFiles() {
    static const QRegularExpression k_cardRe(u"^card\\d+$"_s);

    QStringList files;
    QDirIterator it(u"/sys/class/drm"_s, QDir::Dirs | QDir::NoDotAndDotDot);
    while (it.hasNext()) {
        const QString path = it.next();
        if (!k_cardRe.match(it.fileName()).hasMatch())
            continue;

        const QString busy = path + u"/device/gpu_busy_percent"_s;
        if (QFile::exists(busy))
            files << busy;
    }
    return files;
}

QString cleanName(QString s) {
    static const QRegularExpression k_noise(u"\\(R\\)|\\(TM\\)|Graphics"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression k_spaces(u"\\s+"_s);
    s.replace(k_noise, {});
    s.replace(k_spaces, u" "_s);
    return s.trimmed();
}

QString parseNvidiaName(const QByteArray& out) {
    const QString first = QString::fromUtf8(out).split(u'\n').value(0).trimmed();
    return first.isEmpty() ? QString() : cleanName(first);
}

QString parseGlxinfoName(const QByteArray& out) {
    const QStringList lines = QString::fromUtf8(out).split(u'\n');
    for (const QString& line : lines) {
        const qsizetype idx = line.indexOf(u"Device:"_s);
        if (idx < 0)
            continue;

        QString rest = line.mid(idx + 7);
        const qsizetype paren = rest.indexOf(u'(');
        if (paren >= 0)
            rest = rest.left(paren);

        const QString cleaned = cleanName(rest);
        if (!cleaned.isEmpty())
            return cleaned;
    }
    return {};
}

QString parseLspciName(const QByteArray& out) {
    static const QRegularExpression k_lineRe(u"vga|3d controller|display"_s, QRegularExpression::CaseInsensitiveOption);

    const QStringList lines = QString::fromUtf8(out).split(u'\n');
    QString match;
    for (const QString& line : lines) {
        if (k_lineRe.match(line).hasMatch()) {
            match = line;
            break;
        }
    }
    if (match.isEmpty())
        return {};

    static const QRegularExpression k_bracketRe(u"\\[([^\\]]+)\\][^\\[]*$"_s);
    const auto bracket = k_bracketRe.match(match);
    if (bracket.hasMatch())
        return cleanName(bracket.captured(1));

    // Split on a colon followed by whitespace so the PCI slot ("00:02.0") is not
    // mistaken for the class/name separator ("controller: Device").
    static const QRegularExpression k_colonRe(u":\\s+(.+)"_s);
    const auto colon = k_colonRe.match(match);
    if (colon.hasMatch())
        return cleanName(colon.captured(1));
    return {};
}

struct NameSource {
    QString program;
    QStringList args;
    QString (*parse)(const QByteArray&);
};

// Name probes in priority order; the first non-empty result wins. Which of them run
// depends on the resolved type.
const std::array<NameSource, 3>& nameSources() {
    static const std::array<NameSource, 3> k_sources = {
        {
            {
                .program = u"nvidia-smi"_s,
                .args = { u"--query-gpu=name"_s, u"--format=csv,noheader"_s },
                .parse = &parseNvidiaName,
            },
            {
                .program = u"glxinfo"_s,
                .args = { u"-B"_s },
                .parse = &parseGlxinfoName,
            },
            {
                .program = u"lspci"_s,
                .args = {},
                .parse = &parseLspciName,
            },
        },
    };
    return k_sources;
}

// Indices within nameSources(): nvidia-smi, then the driver-agnostic probes.
constexpr int k_nvidiaSource = 0;
constexpr int k_firstGenericSource = 1;

} // namespace

GpuDevice::GpuDevice(QObject* parent)
    : QObject(parent) {}

GpuType GpuDevice::type() const {
    return m_type;
}

QString GpuDevice::name() const {
    return m_name;
}

bool GpuDevice::detecting() const {
    return m_detecting;
}

qreal GpuDevice::percentage() const {
    return m_percentage;
}

qreal GpuDevice::temperature() const {
    return m_temperature;
}

QString GpuDevice::key() const {
    return m_key;
}

void GpuDevice::setType(GpuType value) {
    if (value == m_type)
        return;
    m_type = value;
    emit typeChanged();
}

void GpuDevice::setName(QString value) {
    if (value == m_name)
        return;
    m_name = std::move(value);
    emit nameChanged();
}

void GpuDevice::setDetecting(bool value) {
    if (value == m_detecting)
        return;
    m_detecting = value;
    emit detectingChanged();
}

void GpuDevice::setPercentage(qreal value) {
    if (std::abs(value - m_percentage) <= 0.0001)
        return;
    m_percentage = value;
    emit percentageChanged();
}

void GpuDevice::setTemperature(qreal value) {
    if (std::abs(value - m_temperature) <= 0.05)
        return;
    m_temperature = value;
    emit temperatureChanged();
}

void GpuDevice::setKey(QString value) {
    m_key = std::move(value);
}

Gpu::Gpu(QObject* parent)
    : TickingService(parent) {
    m_busyFiles = gpuBusyFiles();
    m_nvtopAvailable = !QStandardPaths::findExecutable(u"nvtop"_s).isEmpty();

    const auto* svc = caelestia::shell::config::ConfigSingleton::instance()->services();
    m_userType = svc->gpuType();
    QObject::connect(svc, &caelestia::shell::config::ServiceConfig::gpuTypeChanged, this, [this, svc] {
        const GpuType value = svc->gpuType();
        if (value == m_userType)
            return;
        m_userType = value;
        resolveGpu();
    });

    resolveGpu();
}

GpuType Gpu::type() const {
    return m_type;
}

QString Gpu::name() const {
    return m_name;
}

bool Gpu::detecting() const {
    return m_detecting;
}

qreal Gpu::percentage() const {
    return m_percentage;
}

qreal Gpu::temperature() const {
    return m_temperature;
}

QVariantList Gpu::devices() const {
    QVariantList list;
    list.reserve(m_devices.size());
    for (auto* device : std::as_const(m_devices))
        list.append(QVariant::fromValue(static_cast<QObject*>(device)));
    return list;
}

void Gpu::setType(GpuType value) {
    if (value == m_type)
        return;
    m_type = value;
    if (m_type == GpuType::None)
        resetUsage();
    emit typeChanged();
    syncLegacyDevice();
}

void Gpu::setName(QString value) {
    if (value == m_name)
        return;
    m_name = std::move(value);
    emit nameChanged();
    syncLegacyDevice();
}

void Gpu::setDetecting(bool value) {
    if (value == m_detecting)
        return;
    m_detecting = value;
    emit detectingChanged();
    syncLegacyDevice();
}

void Gpu::tick() {
    if (m_nvtopAvailable) {
        startNvtopUsage(m_generation);
        return;
    }

    if (m_type == GpuType::Generic) {
        readGenericUsage();
        readGpuTemperature();
    } else if (m_type == GpuType::Nvidia) {
        startNvidiaUsage();
    } else {
        resetUsage();
    }
    syncLegacyDevice();
}

void Gpu::resolveGpu() {
    // Supersede any chain still in flight so its callbacks cannot write stale state
    const int generation = ++m_generation;

    if (m_userType == GpuType::None) {
        clearDevices();
        setType(GpuType::None);
        setName({});
        setDetecting(false);
        resetUsage();
        return;
    }

    if (m_nvtopAvailable) {
        resolveNvtop();
        return;
    }

    clearDevices();

    if (m_userType != GpuType::Auto)
        setType(m_userType);

    setName({});
    setDetecting(true);
    tryNameSource(m_userType == GpuType::Generic ? k_firstGenericSource : k_nvidiaSource, generation);
}

void Gpu::resolveNvtop() {
    clearDevices();
    setDetecting(true);
    startNvtopUsage(m_generation);
}

int Gpu::probeEnd() const {
    return m_userType == GpuType::Nvidia ? k_firstGenericSource : static_cast<int>(nameSources().size());
}

void Gpu::tryNameSource(int index, int generation) {
    const NameSource& src = nameSources().at(static_cast<std::size_t>(index));
    runProcess(src.program, src.args, [this, index, generation, parse = src.parse](const QByteArray& out) {
        finishNameSource(index, generation, parse(out));
    });
}

void Gpu::finishNameSource(int index, int generation, QString name) {
    if (generation != m_generation)
        return; // superseded by a newer resolution

    // Under Auto the NVIDIA name probe doubles as the type probe: a non-empty result
    // means an NVIDIA GPU is present and queryable.
    if (m_userType == GpuType::Auto && index == k_nvidiaSource) {
        if (!name.isEmpty())
            setType(GpuType::Nvidia);
        else
            setType(m_busyFiles.isEmpty() ? GpuType::None : GpuType::Generic);

        if (m_type == GpuType::None) {
            setName({});
            setDetecting(false);
            return;
        }
    }

    if (!name.isEmpty()) {
        setName(std::move(name));
        setDetecting(false);
        return;
    }

    // Fall through to the next applicable source
    const int next = index + 1;
    if (next < probeEnd())
        tryNameSource(next, generation);
    else {
        setName({});
        setDetecting(false);
    }
}

void Gpu::runProcess(const QString& program, const QStringList& args, std::function<void(const QByteArray&)> callback) {
    auto* proc = new QProcess(this);
    proc->setStandardErrorFile(QProcess::nullDevice());

    // Deliver the result exactly once, then tear the process down. A crash, a missing
    // binary or a failed run yields empty output so the caller can fall through
    // gracefully: only FailedToStart skips finished(), and a crash reports CrashExit there.
    const auto finish = [proc, callback = std::move(callback)](const QByteArray& out) {
        callback(out);
        proc->deleteLater();
    };

    QObject::connect(proc, &QProcess::finished, this, [finish, proc](int code, QProcess::ExitStatus status) {
        const bool ok = status == QProcess::NormalExit && code == 0; // Fail on crashes and non-zero exit codes
        finish(ok ? proc->readAllStandardOutput() : QByteArray());
    });
    QObject::connect(proc, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError err) {
        if (err == QProcess::FailedToStart)
            finish(QByteArray());
    });

    proc->start(program, args);
}

void Gpu::startNvtopUsage(int generation) {
    if (m_nvtopQuerying || m_userType == GpuType::None)
        return;

    m_nvtopQuerying = true;
    runProcess(u"nvtop"_s, { u"--snapshot"_s, u"--no-processes"_s }, [this, generation](const QByteArray& out) {
        m_nvtopQuerying = false;
        if (generation != m_generation) {
            startNvtopUsage(m_generation);
            return;
        }
        if (out.isEmpty()) {
            m_nvtopAvailable = false;
            resolveGpu();
            return;
        }
        applyNvtopSnapshot(out);
    });
}

void Gpu::applyNvtopSnapshot(const QByteArray& out) {
    QJsonParseError error;
    const QJsonDocument doc = QJsonDocument::fromJson(out, &error);
    if (error.error != QJsonParseError::NoError || !doc.isObject()) {
        m_nvtopAvailable = false;
        resolveGpu();
        return;
    }

    QHash<QString, GpuDevice*> oldDevices;
    QStringList oldKeys;
    for (const auto* device : std::as_const(m_devices)) {
        oldDevices.insert(device->key(), const_cast<GpuDevice*>(device));
        oldKeys << device->key();
    }

    QList<GpuDevice*> newDevices;
    QStringList newKeys;
    const auto devices = doc.object().value(u"devices"_s).toArray();
    for (const auto& value : devices) {
        if (!value.isObject())
            continue;
        const QJsonObject object = value.toObject();

        const QString processingUnit = object.value(u"processing_unit"_s).toString();
        if (!processingUnit.isEmpty() && processingUnit != u"GPU"_s)
            continue;

        const QString vendor = object.value(u"vendor"_s).toString();
        if (m_userType == GpuType::Nvidia && vendor != u"NVIDIA"_s)
            continue;
        if (m_userType == GpuType::Generic && vendor == u"NVIDIA"_s)
            continue;

        const QString name = cleanName(object.value(u"device_name"_s).toString());
        if (name.isEmpty())
            continue;

        QString key = object.value(u"pci"_s).toString();
        if (key.isEmpty())
            key = name;

        auto* device = oldDevices.take(key);
        if (!device)
            device = new GpuDevice(this);
        device->setKey(key);
        device->setType(vendor == u"NVIDIA"_s ? GpuType::Nvidia : GpuType::Generic);
        device->setName(name);
        device->setDetecting(false);

        qreal percentage = 0.0;
        if (object.value(u"gpu_util"_s).isDouble())
            percentage = object.value(u"gpu_util"_s).toDouble() / 100.0;
        device->setPercentage(percentage);

        qreal temperature = 0.0;
        const QString tempKey = object.contains(u"hotspot_temp"_s) ? u"hotspot_temp"_s : u"temp"_s;
        if (object.value(tempKey).isDouble())
            temperature = object.value(tempKey).toDouble() / 1000.0 - 273.15;
        device->setTemperature(temperature);

        newDevices.append(device);
        newKeys << key;
    }

    for (auto* device : std::as_const(oldDevices))
        device->deleteLater();

    const bool changed = oldKeys != newKeys;
    m_devices = std::move(newDevices);
    if (changed)
        emit devicesChanged();
    updateLegacyFromDevices();
}

void Gpu::updateLegacyFromDevices() {
    if (m_devices.isEmpty()) {
        setType(GpuType::None);
        setName({});
        setDetecting(false);
        resetUsage();
        return;
    }

    const auto* device = m_devices.first();
    setType(device->type());
    setName(device->name());
    setDetecting(false);

    const qreal percentage = device->percentage();
    if (std::abs(percentage - m_percentage) > 0.0001) {
        m_percentage = percentage;
        emit percentageChanged();
    }
    const qreal temperature = device->temperature();
    if (std::abs(temperature - m_temperature) > 0.05) {
        m_temperature = temperature;
        emit temperatureChanged();
    }
}

void Gpu::clearDevices() {
    if (m_devices.isEmpty())
        return;
    for (auto* device : std::as_const(m_devices))
        device->deleteLater();
    m_devices.clear();
    emit devicesChanged();
}

void Gpu::syncLegacyDevice() {
    if (m_nvtopAvailable)
        return;

    if (m_type == GpuType::None) {
        clearDevices();
        return;
    }

    GpuDevice* device = m_devices.value(0);
    if (!device) {
        device = new GpuDevice(this);
        device->setKey(u"legacy"_s);
        m_devices.append(device);
        emit devicesChanged();
    }

    device->setType(m_type);
    device->setName(m_name);
    device->setDetecting(m_detecting);
    device->setPercentage(m_percentage);
    device->setTemperature(m_temperature);
}

void Gpu::readGenericUsage() {
    qreal sum = 0.0;
    int count = 0;
    for (const QString& path : std::as_const(m_busyFiles)) {
        QFile f(path);
        if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
            continue;
        bool ok = false;
        const qreal v = f.readAll().trimmed().toDouble(&ok);
        f.close();
        if (ok) {
            sum += v;
            ++count;
        }
    }
    const qreal newPerc = count > 0 ? sum / count / 100.0 : 0.0;
    if (std::abs(newPerc - m_percentage) > 0.0001) {
        m_percentage = newPerc;
        emit percentageChanged();
    }
}

void Gpu::startNvidiaUsage() {
    if (m_nvidiaQuerying)
        return;
    m_nvidiaQuerying = true;
    const int generation = m_generation;
    runProcess(u"nvidia-smi"_s,
        { u"--query-gpu=utilization.gpu,temperature.gpu"_s, u"--format=csv,noheader,nounits"_s },
        [this, generation](const QByteArray& out) {
            m_nvidiaQuerying = false;

            // The type moved out from under the sample, so it no longer describes the GPU
            if (generation != m_generation)
                return;

            const QList<QByteArray> parts = out.trimmed().split(',');
            if (parts.size() < 2)
                return;
            bool ok1 = false;
            bool ok2 = false;
            const qreal usage = parts.at(0).trimmed().toDouble(&ok1) / 100.0;
            const qreal temp = parts.at(1).trimmed().toDouble(&ok2);
            if (ok1 && std::abs(usage - m_percentage) > 0.0001) {
                m_percentage = usage;
                emit percentageChanged();
            }
            if (ok2 && std::abs(temp - m_temperature) > 0.05) {
                m_temperature = temp;
                emit temperatureChanged();
            }
            syncLegacyDevice();
        });
}

void Gpu::readGpuTemperature() {
    const auto t = sensorslib::gpuPciAverageTemp();
    const qreal newTemp = t.value_or(0.0);
    if (std::abs(newTemp - m_temperature) > 0.05) {
        m_temperature = newTemp;
        emit temperatureChanged();
    }
}

void Gpu::resetUsage() {
    if (std::abs(m_percentage) > 0.0001) {
        m_percentage = 0.0;
        emit percentageChanged();
    }
    if (std::abs(m_temperature) > 0.05) {
        m_temperature = 0.0;
        emit temperatureChanged();
    }
}

} // namespace caelestia::shell::services
