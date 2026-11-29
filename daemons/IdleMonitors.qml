pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.Services
import Caelestia.State
import qs.services
import qs.modules.lock

Scope {
    id: root

    required property Lock lock
    readonly property var idleConfig: GlobalConfig.general.idle
    // Preserve the built-in idle schedule until one of the delays is configured.
    readonly property bool useTimeoutOverrides: !idleConfig.customTimeouts && idleConfig.hasTimeoutOverrides
    readonly property bool hasPlayer: Players.list.some(p => p.isPlaying)
    readonly property bool isCharging: !UPower.onBattery
    readonly property bool enabled: {
        if (RuntimeState.inhibitIdle)
            return false;
        if (GlobalConfig.general.idle.inhibitWhenAudio && hasPlayer)
            return false;
        if (GlobalConfig.general.idle.inhibitWhenCharging && isCharging)
            return false;
        return true;
    }

    function handleIdleAction(action: var): void {
        if (!action)
            return;

        if (action === "lock")
            lock.lock.locked = true;
        else if (action === "unlock")
            lock.lock.locked = false;
        else if (typeof action === "string")
            Hypr.dispatch(Hypr.usingLua && ["dpms off", "dpms on"].includes(action) ? `hl.dsp.dpms({ action = "${action === "dpms off" ? "disable" : "enable"}" })` : action);
        else if (!SessionManager.exec(action))
            Quickshell.execDetached(action);
    }

    Connections {
        function onAboutToSleep(): void {
            if (GlobalConfig.general.idle.lockBeforeSleep)
                root.lock.lock.locked = true;
        }

        function onLockRequested(): void {
            root.lock.lock.locked = true;
        }

        function onUnlockRequested(): void {
            root.lock.lock.unlock();
        }

        target: SessionManager
    }

    Variants {
        model: GlobalConfig.general.idle.timeouts.values

        IdleMonitor {
            required property var modelData
            readonly property bool automaticLock: root.useTimeoutOverrides && modelData.idleAction === "lock"
            readonly property bool standbyAfterLock: root.useTimeoutOverrides && typeof modelData.idleAction !== "string" && modelData.idleAction?.[0] === "suspendThenHibernate"

            enabled: {
                if (!root.enabled || !(modelData.enabled ?? true))
                    return false;
                if (automaticLock && root.idleConfig.lockDelayMinutes === 0)
                    return false;
                if (standbyAfterLock && (root.idleConfig.standbyDelayMinutes === 0 || !root.lock.lock.secure))
                    return false;
                if (modelData.inhibitWhenAudio && root.hasPlayer)
                    return false;
                if (modelData.inhibitWhenCharging && root.isCharging)
                    return false;
                return true;
            }
            timeout: {
                if (automaticLock)
                    return root.idleConfig.lockDelayMinutes * 60;
                if (standbyAfterLock)
                    return root.idleConfig.standbyDelayMinutes * 60;
                return modelData.timeout;
            }
            respectInhibitors: modelData.respectInhibitors ?? true
            onIsIdleChanged: {
                if (!isIdle || enabled)
                    root.handleIdleAction(isIdle ? modelData.idleAction : modelData.returnAction);
            }
        }
    }
}
