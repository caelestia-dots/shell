#include "cpu.hpp"

#include <qfile.h>
#include <qregularexpression.h>

#include <cmath>
#include <utility>

#include "sensorslib.hpp"

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

QString cpuInfoField(const QString& block, const QString& key) {
    const QRegularExpression re(u"^"_s + key + u"\\s*:\\s*(.+)"_s,
        QRegularExpression::CaseInsensitiveOption | QRegularExpression::MultilineOption);
    const auto match = re.match(block);
    return match.hasMatch() ? match.captured(1).trimmed() : QString();
}

} // namespace

CpuDevice::CpuDevice(QObject* parent)
    : QObject(parent) {}

QString CpuDevice::name() const {
    return m_name;
}

qreal CpuDevice::percentage() const {
    return m_percentage;
}

qreal CpuDevice::temperature() const {
    return m_temperature;
}

int CpuDevice::socket() const {
    return m_socket;
}

void CpuDevice::setName(QString value) {
    if (value == m_name)
        return;
    m_name = std::move(value);
    emit nameChanged();
}

void CpuDevice::setPercentage(qreal value) {
    if (std::abs(value - m_percentage) <= 0.0001)
        return;
    m_percentage = value;
    emit percentageChanged();
}

void CpuDevice::setTemperature(qreal value) {
    if (std::abs(value - m_temperature) <= 0.05)
        return;
    m_temperature = value;
    emit temperatureChanged();
}

void CpuDevice::setSocket(int value) {
    if (value == m_socket)
        return;
    m_socket = value;
    emit socketChanged();
}

Cpu::Cpu(QObject* parent)
    : TickingService(parent) {
    readNameOnce();
}

QString Cpu::name() const {
    return m_name;
}

qreal Cpu::percentage() const {
    return m_percentage;
}

qreal Cpu::temperature() const {
    return m_temperature;
}

QVariantList Cpu::devices() const {
    QVariantList list;
    list.reserve(m_devices.size());
    for (auto* device : std::as_const(m_devices))
        list.append(QVariant::fromValue(static_cast<QObject*>(device)));
    return list;
}

void Cpu::tick() {
    if (!m_nameLoaded)
        readNameOnce();
    refreshPercentage();
    refreshTemperature();
    refreshDevicePercentages();
    refreshDeviceTemperatures();
}

void Cpu::readNameOnce() {
    QFile f(u"/proc/cpuinfo"_s);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return;
    const QString data = QString::fromLatin1(f.readAll());
    f.close();

    QMap<int, QList<int>> socketCpus;
    QHash<int, int> cpuSockets;
    QMap<int, QString> socketNames;

    const QStringList blocks = data.split(u"\n\n"_s);
    for (QString block : blocks) {
        block = block.trimmed();
        if (block.isEmpty())
            continue;

        const QString processor = cpuInfoField(block, u"processor"_s);
        if (processor.isEmpty())
            continue;
        bool processorOk = false;
        const int logicalCpu = processor.toInt(&processorOk);
        if (!processorOk)
            continue;

        QString socket = cpuInfoField(block, u"physical id"_s);
        if (socket.isEmpty())
            socket = cpuInfoField(block, u"socket id"_s);
        bool socketOk = false;
        const int socketId = socket.isEmpty() ? 0 : socket.toInt(&socketOk);
        if (!socket.isEmpty() && !socketOk)
            continue;

        socketCpus[socketId].append(logicalCpu);
        cpuSockets.insert(logicalCpu, socketId);

        const QString model = cleanName(cpuInfoField(block, u"model name"_s));
        if (!model.isEmpty())
            socketNames[socketId] = model;
    }

    if (socketCpus.isEmpty())
        return;

    QList<CpuDevice*> newDevices;
    for (auto it = socketCpus.constBegin(); it != socketCpus.constEnd(); ++it) {
        auto* device = new CpuDevice(this);
        device->setSocket(it.key());
        device->setName(socketNames.value(it.key(), u"CPU %1"_s.arg(it.key() + 1)));
        newDevices.append(device);
    }

    for (auto* device : std::as_const(m_devices))
        device->deleteLater();
    m_devices = std::move(newDevices);
    m_socketCpus = std::move(socketCpus);
    m_cpuSockets = std::move(cpuSockets);
    m_nameLoaded = true;

    const QString aggregateName = m_devices.first()->name();
    if (aggregateName != m_name) {
        m_name = aggregateName;
        emit nameChanged();
    }
    emit devicesChanged();
}

void Cpu::refreshPercentage() {
    QFile f(u"/proc/stat"_s);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return;
    const QByteArray data = f.readAll();
    f.close();

    static const QRegularExpression k_re(
        u"^cpu\\s+(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+(\\d+)"_s);
    const auto match = k_re.match(QString::fromLatin1(data));
    if (!match.hasMatch())
        return;

    quint64 total = 0;
    quint64 idle = 0;
    for (int i = 1; i <= 7; ++i) {
        const quint64 v = match.captured(i).toULongLong();
        total += v;
        if (i == 4 || i == 5)
            idle += v;
    }

    const quint64 totalDiff = total > m_lastTotal ? total - m_lastTotal : 0;
    const quint64 idleDiff = idle > m_lastIdle ? idle - m_lastIdle : 0;
    const qreal newPerc = totalDiff > 0 ? 1.0 - static_cast<qreal>(idleDiff) / static_cast<qreal>(totalDiff) : 0.0;

    m_lastTotal = total;
    m_lastIdle = idle;

    if (std::abs(newPerc - m_percentage) > 0.0001) {
        m_percentage = newPerc;
        emit percentageChanged();
    }
}

void Cpu::refreshDevicePercentages() {
    if (m_devices.isEmpty())
        return;

    QFile f(u"/proc/stat"_s);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return;
    const QString data = QString::fromLatin1(f.readAll());
    f.close();

    static const QRegularExpression k_re(
        u"^cpu(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+(\\d+)\\s+(\\d+)"_s);

    QHash<int, quint64> totals;
    QHash<int, quint64> idles;
    const QStringList lines = data.split(u'\n');
    for (const QString& line : lines) {
        const auto match = k_re.match(line);
        if (!match.hasMatch())
            continue;

        const int logicalCpu = match.captured(1).toInt();
        const auto socketIt = m_cpuSockets.constFind(logicalCpu);
        if (socketIt == m_cpuSockets.constEnd())
            continue;
        const int socket = socketIt.value();

        quint64 total = 0;
        quint64 idle = 0;
        for (int i = 2; i <= 8; ++i) {
            const quint64 value = match.captured(i).toULongLong();
            total += value;
            if (i == 5 || i == 6)
                idle += value;
        }
        totals[socket] += total;
        idles[socket] += idle;
    }

    for (auto* device : std::as_const(m_devices)) {
        const int socket = device->socket();
        const auto totalIt = totals.constFind(socket);
        if (totalIt == totals.constEnd())
            continue;

        const quint64 total = totalIt.value();
        const quint64 idle = idles.value(socket, 0);
        const quint64 lastTotal = m_lastDeviceTotal.value(socket, 0);
        const quint64 lastIdle = m_lastDeviceIdle.value(socket, 0);
        const quint64 totalDiff = total > lastTotal ? total - lastTotal : 0;
        const quint64 idleDiff = idle > lastIdle ? idle - lastIdle : 0;
        const qreal newPerc = totalDiff > 0 ? 1.0 - static_cast<qreal>(idleDiff) / static_cast<qreal>(totalDiff) : 0.0;

        m_lastDeviceTotal[socket] = total;
        m_lastDeviceIdle[socket] = idle;
        device->setPercentage(newPerc);
    }
}

void Cpu::refreshTemperature() {
    const auto t = sensorslib::cpuPackageTemp();
    const qreal newTemp = t.value_or(0.0);
    if (std::abs(newTemp - m_temperature) > 0.05) {
        m_temperature = newTemp;
        emit temperatureChanged();
    }
}

void Cpu::refreshDeviceTemperatures() {
    if (m_devices.isEmpty())
        return;

    const auto temps = sensorslib::cpuPackageTemps();
    const qreal fallback = sensorslib::cpuPackageTemp().value_or(0.0);
    for (auto* device : std::as_const(m_devices)) {
        const auto it = temps.constFind(device->socket());
        device->setTemperature(it != temps.constEnd() ? it.value() : fallback);
    }
}

QString Cpu::cleanName(QString s) {
    static const QRegularExpression k_noise(
        u"\\(R\\)|\\(TM\\)|CPU|\\d+(?:th|nd|rd|st) Gen |Core |Processor"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression k_spaces(u"\\s+"_s);

    s.replace(k_noise, {});
    s.replace(k_spaces, u" "_s);
    return s.trimmed();
}

} // namespace caelestia::shell::services
