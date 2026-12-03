pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.UPower

// Tracks the battery of the first wireless mouse UPower reports.
// Many wireless mice (e.g. Logitech HID++) are removed from UPower while they sleep,
// so the last known reading is kept and marked as asleep until the mouse reports again.
Singleton {
    id: root

    readonly property UPowerDevice device: UPower.devices.values.find(d => d.type === UPowerDeviceType.Mouse && d.isPresent) ?? null

    // True once a mouse has been seen since the shell started
    readonly property bool known: device !== null || seen
    // True while the mouse is known but not currently reported by UPower
    readonly property bool asleep: device === null && known

    readonly property real level: device ? Math.max(0, Math.min(1, device.percentage)) : lastLevel
    readonly property bool charging: device ? [UPowerDeviceState.Charging, UPowerDeviceState.FullyCharged, UPowerDeviceState.PendingCharge].includes(device.state) : false
    readonly property bool fullyCharged: device?.state === UPowerDeviceState.FullyCharged
    readonly property string model: device?.model || lastModel

    property bool seen: false
    property real lastLevel: 0
    property string lastModel: ""

    function remember(): void {
        if (!device)
            return;
        lastLevel = Math.max(0, Math.min(1, device.percentage));
        lastModel = device.model;
        seen = true;
    }

    onDeviceChanged: remember()

    Connections {
        function onPercentageChanged(): void {
            root.remember();
        }

        target: root.device
    }
}
