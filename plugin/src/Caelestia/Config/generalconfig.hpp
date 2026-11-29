#pragma once

#include <qstring.h>
#include <qstringlist.h>
#include <qvariantlist.h>

#include "settings/objectnode.hpp"
#include "util/i18n.hpp"
#include "common.hpp"

namespace caelestia::shell::config {

using Qt::StringLiterals::operator""_s;
using settings::vmap;
using util::i18n::mark;

class GeneralApps : public settings::ObjectNode {
    CONFIG_NODE(GeneralApps, settings::ObjectNode)

    CONFIG_PROPERTY(QStringList, terminal, { u"foot"_s })
    CONFIG_PROPERTY(QStringList, audio, { u"pwvucontrol"_s })
    CONFIG_PROPERTY(QStringList, playback, { u"mpv"_s })
    CONFIG_PROPERTY(QStringList, explorer, { u"thunar"_s })
};

class GeneralIdleTimeout : public settings::ObjectNode {
    CONFIG_NODE(GeneralIdleTimeout, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_PROPERTY(int, timeout, 300)
    CONFIG_PROPERTY(QVariant, idleAction, {}, .allowedTypes = settings::unionTypes<QString, QStringList>())
    CONFIG_PROPERTY(QVariant, returnAction, {}, .allowedTypes = settings::unionTypes<QString, QStringList>())
    CONFIG_PROPERTY(bool, inhibitWhenAudio, false)
    CONFIG_PROPERTY(bool, inhibitWhenCharging, false)
    CONFIG_PROPERTY(bool, respectInhibitors, true)
};
CONFIG_LIST_TYPE(GeneralIdleTimeout, GeneralIdleTimeoutList)

class GeneralIdle : public settings::ObjectNode {
    CONFIG_NODE_NO_CTOR(GeneralIdle, settings::ObjectNode)
    QML_ANONYMOUS

    Q_PROPERTY(bool customTimeouts READ customTimeouts NOTIFY customTimeoutsChanged)
    Q_PROPERTY(bool hasTimeoutOverrides READ hasTimeoutOverrides NOTIFY hasTimeoutOverridesChanged)
    Q_PROPERTY(int lockDelayMinutes READ lockDelayMinutes NOTIFY lockMinutesChanged)
    Q_PROPERTY(int standbyDelayMinutes READ standbyDelayMinutes NOTIFY standbyMinutesChanged)
    Q_PROPERTY(int maxDelayMinutes READ maxDelayMinutes CONSTANT)

public:
    explicit GeneralIdle(GeneralIdle* fallback = nullptr, QObject* parent = nullptr, bool globalOnly = false)
        : settings::ObjectNode(fallback, parent, globalOnly) {
        connect(m_timeouts, &settings::ListNode::elementsChanged, this, &GeneralIdle::customTimeoutsChanged);
        connect(this, &GeneralIdle::lockMinutesChanged, this, &GeneralIdle::hasTimeoutOverridesChanged);
        connect(this, &GeneralIdle::standbyMinutesChanged, this, &GeneralIdle::hasTimeoutOverridesChanged);
    }

    [[nodiscard]] bool customTimeouts() const { return m_timeouts->isOverride(u"values"_s); }

    [[nodiscard]] bool hasTimeoutOverrides() const {
        return isDelayValid(lockMinutes()) || isDelayValid(standbyMinutes());
    }

    [[nodiscard]] int lockDelayMinutes() const {
        return isDelayValid(lockMinutes()) ? lockMinutes() : k_defaultLockMinutes;
    }

    [[nodiscard]] int standbyDelayMinutes() const {
        return isDelayValid(standbyMinutes()) ? standbyMinutes() : k_defaultIdleSleepMinutes - k_defaultLockMinutes;
    }

    [[nodiscard]] static int maxDelayMinutes() { return k_maxDelayMinutes; }

signals:
    void customTimeoutsChanged();
    void hasTimeoutOverridesChanged();

private:
    static constexpr int k_defaultLockMinutes = 3;
    static constexpr int k_defaultIdleSleepMinutes = 10;
    static constexpr int k_maxDelayMinutes = 60;

    static bool isDelayValid(int minutes) { return minutes >= 0 && minutes <= k_maxDelayMinutes; }

    CONFIG_PROPERTY(bool, lockBeforeSleep, true)
    CONFIG_PROPERTY(bool, inhibitWhenAudio, true)
    CONFIG_PROPERTY(bool, inhibitWhenCharging, false)
    CONFIG_PROPERTY(int, lockMinutes, -1)
    CONFIG_PROPERTY(int, standbyMinutes, -1)
    CONFIG_LIST(GeneralIdleTimeoutList, timeouts,
        DEFAULT_ARG({
            vmap({
                { u"timeout"_s, k_defaultLockMinutes * 60 },
                { u"idleAction"_s, u"lock"_s },
            }),
            vmap({
                { u"timeout"_s, 300 },
                { u"idleAction"_s, u"dpms off"_s },
                { u"returnAction"_s, u"dpms on"_s },
            }),
            vmap({
                { u"timeout"_s, k_defaultIdleSleepMinutes * 60 },
                { u"idleAction"_s, QStringList{ u"suspendThenHibernate"_s } },
            }),
        }))
};

class GeneralBatteryWarnLevel : public settings::ObjectNode {
    CONFIG_NODE(GeneralBatteryWarnLevel, settings::ObjectNode)

    CONFIG_PROPERTY(int, level, -1)
    CONFIG_PROPERTY(QString, title, {})
    CONFIG_PROPERTY(QString, message, {})
    CONFIG_PROPERTY(QString, icon, {})
    CONFIG_PROPERTY(bool, critical, false)
};
CONFIG_LIST_TYPE(GeneralBatteryWarnLevel, GeneralBatteryWarnList)

class GeneralBattery : public settings::ObjectNode {
    CONFIG_NODE(GeneralBattery, settings::ObjectNode)

    CONFIG_LIST(GeneralBatteryWarnList, warnLevels,
        DEFAULT_ARG({
            vmap({
                { u"level"_s, 20 },
                { u"title"_s, mark(u"Low battery"_s) },
                { u"message"_s, mark(u"You might want to plug in a charger"_s) },
                { u"icon"_s, u"battery_android_frame_2"_s },
            }),
            vmap({
                { u"level"_s, 10 },
                { u"title"_s, mark(u"Did you see the previous message?"_s) },
                { u"message"_s, mark(u"You should probably plug in a charger <b>now</b>"_s) },
                { u"icon"_s, u"battery_android_frame_1"_s },
            }),
            vmap({
                { u"level"_s, 5 },
                { u"title"_s, mark(u"Critical battery level"_s) },
                { u"message"_s, mark(u"PLUG THE CHARGER RIGHT NOW!!"_s) },
                { u"icon"_s, u"battery_android_alert"_s },
                { u"critical"_s, true },
            }),
        }))
    CONFIG_PROPERTY(int, criticalLevel, 3)
};

class GeneralConfig : public settings::ObjectNode {
    CONFIG_NODE(GeneralConfig, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(QString, logo, {})
    CONFIG_GLOBAL_PROPERTY(QString, language, {})
    CONFIG_PROPERTY(bool, showOverFullscreen, false)
    CONFIG_PROPERTY(qreal, mediaGifSpeedAdjustment, 300)
    CONFIG_PROPERTY(qreal, sessionGifSpeed, 0.7)
    CONFIG_GLOBAL_SUBOBJECT(GeneralApps, apps)
    CONFIG_GLOBAL_SUBOBJECT(GeneralIdle, idle)
    CONFIG_GLOBAL_SUBOBJECT(GeneralBattery, battery)
};

} // namespace caelestia::shell::config
