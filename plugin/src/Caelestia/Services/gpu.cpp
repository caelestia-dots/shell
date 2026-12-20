#include "gpu.hpp"

#include <qdir.h>
#include <qdiriterator.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qpointer.h>
#include <qregularexpression.h>
#include <qset.h>
#include <qthreadpool.h>

#include "config/rootnodes.hpp"
#include "config/serviceconfig.hpp"
#include "gpu_classification.hpp"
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
        if (!k_cardRe.match(it.fileName()).hasMatch()) {
            continue;
        }
        const QString busy = path + u"/device/gpu_busy_percent"_s;
        if (QFile::exists(busy)) {
            files << busy;
        }
    }
    return files;
}

QString readSysfsValue(const QString& path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    return QString::fromUtf8(file.readAll()).trimmed();
}

QString normalisePciAddress(QString address) {
    address = address.trimmed().toLower();
    static const QRegularExpression k_longDomain(u"^([0-9a-f]{8}):([0-9a-f]{2}:[0-9a-f]{2}\\.[0-7])$"_s);
    const auto match = k_longDomain.match(address);
    if (match.hasMatch()) {
        return match.captured(1).right(4) + u':' + match.captured(2);
    }
    return address;
}

QString gpuVendorName(GpuVendor vendor) {
    switch (vendor) {
    case GpuVendor::Nvidia:
        return u"nvidia"_s;
    case GpuVendor::Amd:
        return u"amd"_s;
    case GpuVendor::Intel:
        return u"intel"_s;
    case GpuVendor::Unknown:
        return u"unknown"_s;
    }
    return u"unknown"_s;
}

QString gpuFormFactorName(GpuFormFactor formFactor) {
    switch (formFactor) {
    case GpuFormFactor::Integrated:
        return u"integrated"_s;
    case GpuFormFactor::Discrete:
        return u"discrete"_s;
    case GpuFormFactor::Unknown:
        return u"unknown"_s;
    }
    return u"unknown"_s;
}

QString pciPrimeSelector(const QString& address) {
    QString selector = address;
    selector.replace(u':', u'_').replace(u'.', u'_');
    return u"pci-"_s + selector;
}

QString vulkanDeviceSelector(const QString& pciId) {
    const QStringList parts = pciId.split(u':');
    if (parts.size() != 2) {
        return {};
    }
    return u"0x"_s + parts.at(0) + u":0x"_s + parts.at(1);
}

QString firstExistingDriver(const QStringList& candidates) {
    for (const QString& candidate : candidates) {
        if (QFileInfo::exists(candidate)) {
            return candidate;
        }
    }
    return {};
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
        if (idx < 0) {
            continue;
        }

        QString rest = line.mid(idx + 7);
        const qsizetype paren = rest.indexOf(u'(');
        if (paren >= 0) {
            rest = rest.left(paren);
        }

        const QString cleaned = cleanName(rest);
        if (!cleaned.isEmpty()) {
            return cleaned;
        }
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

    if (match.isEmpty()) {
        return {};
    }

    static const QRegularExpression k_bracketRe(u"\\[([^\\]]+)\\][^\\[]*$"_s);
    const auto bracket = k_bracketRe.match(match);
    if (bracket.hasMatch()) {
        return cleanName(bracket.captured(1));
    }

    // Split on a colon followed by whitespace so the PCI slot ("00:02.0") is not
    // mistaken for the class/name separator ("controller: Device").
    static const QRegularExpression k_colonRe(u":\\s+(.+)"_s);
    const auto colon = k_colonRe.match(match);
    if (colon.hasMatch()) {
        return cleanName(colon.captured(1));
    }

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

Gpu::Gpu(QObject* parent)
    : TickingService(parent) {
    m_busyFiles = gpuBusyFiles();

    const auto* svc = caelestia::shell::config::ConfigSingleton::instance()->services();
    m_userType = svc->gpuType();
    QObject::connect(svc, &caelestia::shell::config::ServiceConfig::gpuTypeChanged, this, [this, svc] {
        const GpuType value = svc->gpuType();
        if (value == m_userType) {
            return;
        }
        m_userType = value;
        resolveGpu();
    });

    discoverDevices();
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
    return m_devices;
}

bool Gpu::hasMultipleDevices() const {
    return m_devices.size() > 1;
}

QVariantMap Gpu::environmentFor(const QString& deviceId) const {
    if (deviceId.isEmpty()) {
        return {};
    }

    QVariantMap device;
    for (const QVariant& value : m_devices) {
        const QVariantMap candidate = value.toMap();
        if (candidate.value(u"id"_s).toString() == deviceId) {
            device = candidate;
            break;
        }
    }
    if (device.isEmpty()) {
        return {};
    }

    const QString vendor = device.value(u"vendor"_s).toString();
    const QString pciId = device.value(u"pciId"_s).toString();
    const QString address = device.value(u"id"_s).toString();
    QVariantMap environment;
    const auto remove = [&environment](const QString& key) {
        environment.insert(key, QString());
    };

    remove(u"DRI_PRIME"_s);
    remove(u"MESA_VK_DEVICE_SELECT"_s);
    remove(u"VK_LOADER_DEVICE_SELECT"_s);
    remove(u"VK_DRIVER_FILES"_s);
    remove(u"VK_ICD_FILENAMES"_s);
    remove(u"__NV_PRIME_RENDER_OFFLOAD"_s);
    remove(u"__NV_PRIME_RENDER_OFFLOAD_PROVIDER"_s);
    remove(u"__VK_LAYER_NV_optimus"_s);
    remove(u"__GLX_VENDOR_LIBRARY_NAME"_s);
    remove(u"LIBVA_DRIVER_NAME"_s);
    remove(u"VDPAU_DRIVER"_s);
    remove(u"GBM_BACKEND"_s);

    if (vendor == u"nvidia"_s) {
        bool hasNvidiaIndex = false;
        const int nvidiaIndex = device.value(u"nvidiaIndex"_s).toInt(&hasNvidiaIndex);
        environment.insert(u"DRI_PRIME"_s, pciPrimeSelector(address));
        environment.insert(u"VK_LOADER_DEVICE_SELECT"_s, vulkanDeviceSelector(pciId));
        environment.insert(u"__NV_PRIME_RENDER_OFFLOAD"_s, u"1"_s);
        if (hasNvidiaIndex) {
            environment.insert(u"__NV_PRIME_RENDER_OFFLOAD_PROVIDER"_s, u"NVIDIA-G%1"_s.arg(nvidiaIndex));
        }
        environment.insert(u"__VK_LAYER_NV_optimus"_s, u"NVIDIA_only"_s);
        environment.insert(u"__GLX_VENDOR_LIBRARY_NAME"_s, u"nvidia"_s);
        environment.insert(u"LIBVA_DRIVER_NAME"_s, u"nvidia"_s);
        environment.insert(u"VDPAU_DRIVER"_s, u"nvidia"_s);
        const QString driver = firstExistingDriver({ u"/usr/share/vulkan/icd.d/nvidia_icd.json"_s });
        if (!driver.isEmpty()) {
            environment.insert(u"VK_ICD_FILENAMES"_s, driver);
        }
        return environment;
    }

    if (vendor == u"amd"_s || vendor == u"intel"_s) {
        environment.insert(u"__GLX_VENDOR_LIBRARY_NAME"_s, u"mesa"_s);
        environment.insert(u"DRI_PRIME"_s, pciPrimeSelector(address));
        environment.insert(u"MESA_VK_DEVICE_SELECT"_s, pciId);
        if (vendor == u"amd"_s) {
            environment.insert(u"LIBVA_DRIVER_NAME"_s, u"radeonsi"_s);
        } else if (intelUsesIhd(device.value(u"deviceId"_s).toString().toStdString(),
                       device.value(u"rawName"_s).toString().toStdString())) {
            environment.insert(u"LIBVA_DRIVER_NAME"_s, u"iHD"_s);
        }
        const QString driver =
            firstExistingDriver(vendor == u"intel"_s ? QStringList{ u"/usr/share/vulkan/icd.d/intel_icd.json"_s }
                                                     : QStringList{
                                                           u"/usr/share/vulkan/icd.d/radeon_icd.json"_s,
                                                           u"/usr/share/vulkan/icd.d/radeon_icd.x86_64.json"_s,
                                                       });
        if (!driver.isEmpty()) {
            environment.insert(u"VK_DRIVER_FILES"_s, driver);
        }
    }

    return environment;
}

QString Gpu::defaultDeviceId() const {
    const QString prime = qEnvironmentVariable("DRI_PRIME");
    if (!prime.isEmpty()) {
        for (const QVariant& value : std::as_const(m_devices)) {
            const QVariantMap device = value.toMap();
            if (pciPrimeSelector(device.value(u"id"_s).toString()) == prime) {
                return device.value(u"id"_s).toString();
            }
        }
    }

    const bool nvidiaDefault = qEnvironmentVariable("__NV_PRIME_RENDER_OFFLOAD") == u"1"_s ||
                               qEnvironmentVariable("__GLX_VENDOR_LIBRARY_NAME") == u"nvidia"_s ||
                               qEnvironmentVariable("VK_ICD_FILENAMES").contains(u"nvidia"_s);
    for (const QVariant& value : std::as_const(m_devices)) {
        const QVariantMap device = value.toMap();
        if (nvidiaDefault && device.value(u"vendor"_s).toString() == u"nvidia"_s) {
            return device.value(u"id"_s).toString();
        }
    }
    for (const QVariant& value : std::as_const(m_devices)) {
        const QVariantMap device = value.toMap();
        if (device.value(u"formFactor"_s).toString() == u"integrated"_s) {
            return device.value(u"id"_s).toString();
        }
    }
    return m_devices.isEmpty() ? QString() : m_devices.first().toMap().value(u"id"_s).toString();
}

void Gpu::setType(GpuType value) {
    if (value == m_type) {
        return;
    }
    m_type = value;
    if (m_type == GpuType::None) {
        resetUsage();
    }
    emit typeChanged();
}

void Gpu::setName(QString value) {
    if (value == m_name) {
        return;
    }
    m_name = std::move(value);
    emit nameChanged();
}

void Gpu::setDetecting(bool value) {
    if (value == m_detecting) {
        return;
    }
    m_detecting = value;
    emit detectingChanged();
}

void Gpu::tick() {
    if (m_type == GpuType::Generic) {
        readGenericUsage();
        readGpuTemperature();
    } else if (m_type == GpuType::Nvidia) {
        startNvidiaUsage();
    } else {
        resetUsage();
    }
}

void Gpu::discoverDevices() {
    static const QRegularExpression k_cardRe(u"^card\\d+$"_s);
    QSet<QString> seen;
    QVariantList devices;

    QDirIterator it(u"/sys/class/drm"_s, QDir::Dirs | QDir::NoDotAndDotDot);
    while (it.hasNext()) {
        const QString path = it.next();
        if (!k_cardRe.match(it.fileName()).hasMatch()) {
            continue;
        }

        const QString devicePath = path + u"/device"_s;
        const QString canonical = QFileInfo(devicePath).canonicalFilePath();
        if (canonical.isEmpty() || seen.contains(canonical)) {
            continue;
        }
        seen.insert(canonical);

        QString vendorId = readSysfsValue(devicePath + u"/vendor"_s).toLower();
        QString deviceId = readSysfsValue(devicePath + u"/device"_s).toLower();
        if (vendorId.startsWith(u"0x"_s)) {
            vendorId.remove(0, 2);
        }
        if (deviceId.startsWith(u"0x"_s)) {
            deviceId.remove(0, 2);
        }
        if (vendorId.isEmpty() || deviceId.isEmpty()) {
            continue;
        }

        QString address = readSysfsValue(devicePath + u"/PCI_SLOT_NAME"_s);
        if (address.isEmpty()) {
            address = QFileInfo(canonical).fileName();
        }
        address = normalisePciAddress(address);
        if (address.isEmpty()) {
            continue;
        }

        const GpuVendor vendor = gpuVendorFromId(vendorId.toStdString());
        if (vendor == GpuVendor::Unknown) {
            continue;
        }
        const QString pciId = vendorId + u':' + deviceId;
        const QString rawName = gpuVendorName(vendor).toUpper() + u' ' + pciId;
        devices.append(QVariantMap{
            { u"id"_s, address },
            { u"pciId"_s, pciId },
            { u"vendor"_s, gpuVendorName(vendor) },
            { u"vendorId"_s, vendorId },
            { u"deviceId"_s, deviceId },
            { u"name"_s, rawName },
            { u"rawName"_s, rawName },
            { u"formFactor"_s, gpuFormFactorName(classifyGpu(vendor, deviceId.toStdString(), rawName.toStdString())) },
        });
    }

    m_devices = devices;
    updateDeviceNames();
    emit devicesChanged();

    runDeviceProcess(u"lspci"_s, { u"-D"_s, u"-nn"_s }, [this](const QByteArray& output) {
        mergeLspciNames(output);
    });
    runDeviceProcess(u"nvidia-smi"_s, { u"--query-gpu=index,pci.bus_id,name"_s, u"--format=csv,noheader"_s },
        [this](const QByteArray& output) {
            mergeNvidiaNames(output);
        });
}

void Gpu::mergeLspciNames(const QByteArray& output) {
    if (output.isEmpty()) {
        return;
    }

    static const QRegularExpression k_lineRe(
        u"^([0-9a-fA-F]{4,8}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\\.[0-7])\\s+.*?:\\s+(.+?)\\s+\\[([0-9a-fA-F]{4}):([0-9a-fA-F]{4})\\]"_s);
    const QStringList lines = QString::fromUtf8(output).split(u'\n');
    for (QVariant& value : m_devices) {
        QVariantMap device = value.toMap();
        const QString address = normalisePciAddress(device.value(u"id"_s).toString());
        for (const QString& line : lines) {
            const auto match = k_lineRe.match(line.trimmed());
            if (!match.hasMatch() || normalisePciAddress(match.captured(1)) != address) {
                continue;
            }
            const QString name = match.captured(2).trimmed();
            if (!name.isEmpty()) {
                device.insert(u"rawName"_s, name);
            }
            break;
        }
        value = device;
    }
    updateDeviceNames();
}

void Gpu::mergeNvidiaNames(const QByteArray& output) {
    if (output.isEmpty()) {
        return;
    }

    const QStringList lines = QString::fromUtf8(output).split(u'\n');
    for (QVariant& value : m_devices) {
        QVariantMap device = value.toMap();
        if (device.value(u"vendor"_s).toString() != u"nvidia"_s) {
            continue;
        }
        const QString address = normalisePciAddress(device.value(u"id"_s).toString());
        for (const QString& line : lines) {
            const qsizetype firstComma = line.indexOf(u',');
            const qsizetype secondComma = firstComma < 0 ? -1 : line.indexOf(u',', firstComma + 1);
            if (secondComma < 0 ||
                normalisePciAddress(line.mid(firstComma + 1, secondComma - firstComma - 1)) != address) {
                continue;
            }
            bool ok = false;
            const int nvidiaIndex = line.left(firstComma).trimmed().toInt(&ok);
            if (ok) {
                device.insert(u"nvidiaIndex"_s, nvidiaIndex);
            }
            const QString name = line.mid(secondComma + 1).trimmed();
            if (!name.isEmpty()) {
                device.insert(u"rawName"_s, name);
            }
            break;
        }
        value = device;
    }
    updateDeviceNames();
}

void Gpu::updateDeviceNames() {
    QVariantList updated;
    updated.reserve(m_devices.size());
    for (const QVariant& value : std::as_const(m_devices)) {
        QVariantMap device = value.toMap();
        const GpuVendor vendor = gpuVendorFromId(device.value(u"vendorId"_s).toString().toStdString());
        const QString rawName = device.value(u"rawName"_s).toString();
        QString name = cleanName(rawName);
        if (name.isEmpty()) {
            name = device.value(u"pciId"_s).toString();
        }
        device.insert(u"name"_s, name);
        device.insert(u"formFactor"_s,
            gpuFormFactorName(
                classifyGpu(vendor, device.value(u"deviceId"_s).toString().toStdString(), rawName.toStdString())));
        updated.append(device);
    }
    if (updated == m_devices) {
        return;
    }
    m_devices = updated;
    emit devicesChanged();
}

void Gpu::resolveGpu() {
    // Supersede any chain still in flight so its callbacks cannot write stale state
    const int generation = ++m_generation;

    if (m_userType != GpuType::Auto) {
        setType(m_userType);
    }

    if (m_userType == GpuType::None) {
        setName({});
        setDetecting(false);
        return;
    }

    setName({});
    setDetecting(true);
    tryNameSource(m_userType == GpuType::Generic ? k_firstGenericSource : k_nvidiaSource, generation);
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
    if (generation != m_generation) {
        return; // superseded by a newer resolution
    }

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
    if (next < probeEnd()) {
        tryNameSource(next, generation);
    } else {
        setName({});
        setDetecting(false);
    }
}

void Gpu::runDeviceProcess(
    const QString& program, const QStringList& args, std::function<void(const QByteArray&)> callback) {
    const QPointer<Gpu> guard(this);
    QThreadPool::globalInstance()->start([guard, program, args, callback = std::move(callback)] {
        QProcess process;
        process.setStandardErrorFile(QProcess::nullDevice());
        process.start(program, args);
        QByteArray output;
        if (process.waitForStarted(1000) && process.waitForFinished(3000)) {
            if (process.exitStatus() == QProcess::NormalExit && process.exitCode() == 0) {
                output = process.readAllStandardOutput();
            }
        } else {
            process.kill();
            process.waitForFinished();
        }
        if (!guard) {
            return;
        }
        QMetaObject::invokeMethod(
            guard.data(),
            [guard, callback, output] {
                if (guard) {
                    callback(output);
                }
            },
            Qt::QueuedConnection);
    });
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
        if (err == QProcess::FailedToStart) {
            finish(QByteArray());
        }
    });

    proc->start(program, args);
}

void Gpu::readGenericUsage() {
    qreal sum = 0.0;
    int count = 0;
    for (const QString& path : std::as_const(m_busyFiles)) {
        QFile f(path);
        if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
            continue;
        }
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
    if (m_nvidiaQuerying) {
        return;
    }
    m_nvidiaQuerying = true;
    const int generation = m_generation;
    runProcess(u"nvidia-smi"_s,
        { u"--query-gpu=utilization.gpu,temperature.gpu"_s, u"--format=csv,noheader,nounits"_s },
        [this, generation](const QByteArray& out) {
            m_nvidiaQuerying = false;

            // The type moved out from under the sample, so it no longer describes the GPU
            if (generation != m_generation) {
                return;
            }

            const QList<QByteArray> parts = out.trimmed().split(',');
            if (parts.size() < 2) {
                return;
            }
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
