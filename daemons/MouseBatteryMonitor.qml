import QtQuick
import Quickshell
import Quickshell.Services.UPower
import Caelestia.I18n
import qs.services

// Sends a desktop notification when the wireless mouse battery gets critically low
Scope {
    id: root

    // Percentage at or below which the warning fires
    readonly property int criticalLevel: 10
    // Must climb back above criticalLevel + rearmMargin (or start charging) before it can warn again
    readonly property int rearmMargin: 5

    // Only live readings count; the cached level while asleep is ignored
    readonly property UPowerDevice device: MouseBattery.device
    readonly property int percent: device ? Math.round(device.percentage * 100) : -1
    readonly property bool charging: MouseBattery.charging

    property bool warned: false

    function check(): void {
        if (!device || percent < 0)
            return;

        if (charging || percent > criticalLevel + rearmMargin) {
            warned = false;
            return;
        }

        if (!warned && percent <= criticalLevel) {
            warned = true;
            Quickshell.execDetached(["notify-send", "-u", "critical", "-a", "Caelestia", "-i", "input-mouse", Tr.tr("Mouse battery critically low"), Tr.tr("%1 is at %2%. Charge it soon.").arg(device.model || Tr.tr("Mouse")).arg(percent)]);
        }
    }

    onPercentChanged: check()
    onChargingChanged: check()
    onDeviceChanged: check()
}
