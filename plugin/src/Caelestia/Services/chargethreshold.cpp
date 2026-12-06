#include "chargethreshold.hpp"

#include <qbytearray.h>
#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qstringlist.h>

#include <optional>

namespace caelestia::shell::services {

using Qt::StringLiterals::operator""_s;

namespace {

std::optional<QByteArray> readAttribute(const QString& path) {
    QFile file(path);
    if (file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        const QByteArray value = file.readAll();
        if (file.error() == QFileDevice::NoError) {
            return value.trimmed();
        }
    }

    return std::nullopt;
}

std::optional<bool> isPresentSystemBattery(const QString& path) {
    const auto type = readAttribute(path + u"/type"_s);
    if (!type) {
        return std::nullopt;
    }
    if (*type != "Battery") {
        return false;
    }

    const QString scopePath = path + u"/scope"_s;
    if (QFileInfo::exists(scopePath)) {
        const auto scope = readAttribute(scopePath);
        if (!scope) {
            return std::nullopt;
        }
        if (*scope == "Device") {
            return false;
        }
        if (*scope != "System" && *scope != "Unknown") {
            return std::nullopt;
        }
    }

    const QString presentPath = path + u"/present"_s;
    if (QFileInfo::exists(presentPath)) {
        const auto present = readAttribute(presentPath);
        if (!present) {
            return std::nullopt;
        }
        if (*present == "0") {
            return false;
        }
        if (*present != "1") {
            return std::nullopt;
        }
    }

    return true;
}

QString singleBatteryPath() {
    const QDir root(u"/sys/class/power_supply"_s);
    const QStringList supplies = root.entryList(QDir::Dirs | QDir::NoDotAndDotDot);

    QString batteryPath;

    for (const QString& supply : supplies) {
        const QString path = root.filePath(supply);
        const auto isBattery = isPresentSystemBattery(path);

        if (!isBattery.has_value()) {
            return {};
        }

        if (!*isBattery) {
            continue;
        }

        // Count every present system battery, even without threshold support.
        if (!batteryPath.isEmpty()) {
            return {};
        }

        batteryPath = path;
    }

    return batteryPath;
}

bool thresholdApplies(const QString& batteryPath) {
    const QString modesPath = batteryPath + u"/charge_types"_s;

    // Devices without a mode selector can apply thresholds directly.
    if (!QFileInfo::exists(modesPath)) {
        return true;
    }

    const auto modes = readAttribute(modesPath);
    if (!modes) {
        return false;
    }

    bool supportsCustom = false;
    QByteArray activeMode;

    const auto parts = modes->simplified().split(' ');
    for (QByteArray mode : parts) {
        if (mode.startsWith('[') || mode.endsWith(']')) {
            if (!mode.startsWith('[') || !mode.endsWith(']') || !activeMode.isEmpty()) {
                return false;
            }

            mode = mode.mid(1, mode.size() - 2);
            if (mode.isEmpty()) {
                return false;
            }

            activeMode = mode;
        }

        if (mode == "Custom") {
            supportsCustom = true;
        }
    }

    if (activeMode.isEmpty()) {
        return false;
    }

    // Stored custom thresholds only apply when Custom is selected if it's offered.
    return !supportsCustom || activeMode == "Custom";
}

int applicableThreshold() {
    const QString batteryPath = singleBatteryPath();
    if (batteryPath.isEmpty() || !thresholdApplies(batteryPath)) {
        return 100;
    }

    static const QStringList k_files = {
        u"charge_control_end_threshold"_s,
        u"charge_stop_threshold"_s,
    };

    for (const QString& name : k_files) {
        const auto value = readAttribute(batteryPath + u'/' + name);
        if (!value) {
            continue;
        }

        bool ok = false;
        const int threshold = value->toInt(&ok);
        if (ok && threshold > 0 && threshold <= 100) {
            return threshold;
        }
    }

    return 100;
}

} // namespace

ChargeThreshold::ChargeThreshold(QObject* parent)
    : TickingService(parent) {}

int ChargeThreshold::threshold() const {
    return m_threshold;
}

qreal ChargeThreshold::limit() const {
    return m_threshold / 100.0;
}

bool ChargeThreshold::isLimited() const {
    return m_threshold > 0 && m_threshold < 100;
}

void ChargeThreshold::tick() {
    updateThreshold(applicableThreshold());
}

void ChargeThreshold::updateThreshold(int threshold) {
    if (m_threshold == threshold) {
        return;
    }
    m_threshold = threshold;
    emit thresholdChanged();
}

} // namespace caelestia::shell::services
