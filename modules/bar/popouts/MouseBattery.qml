import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.I18n
import qs.components

ColumnLayout {
    id: root

    readonly property UPowerDevice device: UPower.devices.values.find(d => d.type === UPowerDeviceType.Mouse && d.isPresent) ?? null
    readonly property bool charging: device ? [UPowerDeviceState.Charging, UPowerDeviceState.PendingCharge].includes(device.state) : false

    spacing: Tokens.spacing.small

    StyledText {
        text: root.device ? Tr.tr("%1: %2%").arg(root.device.model || Tr.tr("Mouse")).arg(Math.round(root.device.percentage * 100)) : Tr.tr("No mouse detected")
    }

    StyledText {
        visible: root.device !== null
        text: root.device?.state === UPowerDeviceState.FullyCharged ? Tr.tr("Fully charged") : root.charging ? Tr.tr("Charging") : Tr.tr("Discharging")
    }
}
