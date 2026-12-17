pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower
import Caelestia.Services

Singleton {
    id: root

    property real smoothedPower: 0
    property int smoothedTimeToEmpty: 0
    property real lastSampleMs: 0
    property int shiftCount: 0
    property int shiftDir: 0

    readonly property int timeToEmpty: {
        if (!UPower.onBattery || !UPower.displayDevice.isLaptopBattery)
            return 0;
        return smoothedTimeToEmpty > 0 ? smoothedTimeToEmpty : UPower.displayDevice.timeToEmpty;
    }

    function reset(): void {
        smoothedPower = 0;
        smoothedTimeToEmpty = 0;
        lastSampleMs = 0;
        shiftCount = 0;
        shiftDir = 0;
    }

    function sample(): void {
        const dev = UPower.displayDevice;
        if (!UPower.onBattery || !dev.ready || !dev.isLaptopBattery)
            return;

        const rate = Math.abs(dev.changeRate);
        const energy = dev.energy;
        if (rate < 1.0 || energy <= 0)
            return;

        const now = Date.now();
        if (smoothedPower <= 0 || lastSampleMs <= 0) {
            smoothedPower = rate;
            lastSampleMs = now;
            shiftCount = 0;
            shiftDir = 0;
            smoothedTimeToEmpty = Math.max(1, Math.round((energy / smoothedPower) * 3600));
            return;
        }

        const dt = Math.max(1, Math.min(30, (now - lastSampleMs) / 1000.0));
        if (dt < 0.5)
            return;
        lastSampleMs = now;

        const relDiff = (rate - smoothedPower) / smoothedPower;
        if (Math.abs(relDiff) > 0.25) {
            const dir = relDiff > 0 ? 1 : -1;
            if (dir === shiftDir) {
                shiftCount++;
            } else {
                shiftDir = dir;
                shiftCount = 1;
            }
        } else {
            shiftCount = 0;
            shiftDir = 0;
        }

        // Standard: slow smoothing (~50s) to ignore brief spikes.
        // Persistent shift (3+ consecutive samples in same direction): fast adapt (~12s).
        const tau = shiftCount >= 3 ? 12.0 : 50.0;
        const alpha = dt / (tau + dt);
        smoothedPower = smoothedPower + alpha * (rate - smoothedPower);

        const rawSec = Math.max(1, Math.round((energy / smoothedPower) * 3600));
        const threshold = rawSec < 600 ? 60 : 120;
        if (smoothedTimeToEmpty <= 0 || Math.abs(rawSec - smoothedTimeToEmpty) >= threshold)
            smoothedTimeToEmpty = rawSec;
    }

    Component.onCompleted: sample()

    Timer {
        interval: 10000
        repeat: true
        running: UPower.onBattery && UPower.displayDevice.ready && UPower.displayDevice.isLaptopBattery
        onTriggered: root.sample()
    }

    Connections {
        function onOnBatteryChanged(): void {
            root.reset();
            if (UPower.onBattery)
                root.sample();
        }

        target: UPower
    }

    Connections {
        function onChangeRateChanged(): void {
            root.sample();
        }

        function onEnergyChanged(): void {
            root.sample();
        }

        function onReadyChanged(): void {
            if (UPower.displayDevice.ready)
                root.sample();
        }

        target: UPower.displayDevice
    }

    Connections {
        function onResumed(): void {
            root.reset();
            if (UPower.onBattery)
                root.sample();
        }

        target: SessionManager
    }
}
