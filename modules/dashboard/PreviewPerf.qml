pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Services.UPower
import Caelestia.Config
import Caelestia.Scheme
import Caelestia.Services
import qs.components
import qs.utils

RowLayout {
    id: root

    required property font numFont

    readonly property bool hasBattery: UPower.displayDevice?.isLaptopBattery ?? false
    readonly property bool batteryCharging: [UPowerDeviceState.Charging, UPowerDeviceState.FullyCharged, UPowerDeviceState.PendingCharge].includes(UPower.displayDevice?.state)
    readonly property color batteryColour: !UPower.onBattery || UPower.displayDevice?.percentage > 0.2 ? Colours.palette.secondary : Colours.palette.error

    readonly property bool showCpu: Config.dashboard.preview.showCpu
    readonly property bool showMemory: Config.dashboard.preview.showMemory
    readonly property bool showBattery: Config.dashboard.preview.showBattery && hasBattery
    readonly property bool showNetwork: Config.dashboard.preview.showNetwork
    readonly property bool hasMetrics: showCpu || showMemory || showBattery || showNetwork

    // Slots are sized to the widest value each metric can show, so the notch doesn't jitter
    readonly property real percentSlot: {
        void metrics.font;
        return metrics.advanceWidth("100%");
    }
    readonly property real rateSlot: {
        void metrics.font;
        return Math.max(...["999B", "999K", "9.9M", "888M", "999M"].map(s => metrics.advanceWidth(s)));
    }

    function rateText(bytes: real): string {
        const units = ["B", "K", "M", "G", "T"];
        let v = Math.max(0, bytes || 0);
        let i = 0;
        while (i < units.length - 1 && Math.round(v) >= 1000) {
            v /= 1000;
            i++;
        }
        const digits = i > 0 && Number(v.toFixed(1)) < 10 ? 1 : 0;
        return v.toFixed(digits) + units[i];
    }

    function percentText(value: real): string {
        return isNaN(value) ? "..." : Strings.percentOne(value);
    }

    spacing: Tokens.spacing.medium

    FontMetrics {
        id: metrics

        font: root.numFont
    }

    ServiceRef {
        service: Cpu
    }

    ServiceRef {
        service: Memory
    }

    ServiceRef {
        service: NetworkUsage
    }

    Metric {
        visible: root.showCpu
        icon: "memory"
        value: root.percentText(Cpu.percentage)
        colour: Colours.palette.secondary
        slot: root.percentSlot
    }

    Metric {
        visible: root.showMemory
        icon: "memory_alt"
        value: root.percentText(Memory.percentage)
        colour: Colours.palette.secondary
        slot: root.percentSlot
    }

    Metric {
        visible: root.showBattery
        icon: Icons.getBatteryIcon(UPower.displayDevice.percentage, root.batteryCharging)
        value: root.percentText(UPower.displayDevice.percentage)
        colour: root.batteryColour
        slot: root.percentSlot
    }

    RowLayout {
        visible: root.showNetwork
        spacing: Math.round(Tokens.spacing.medium * 0.75)

        Metric {
            icon: "arrow_downward"
            value: root.rateText(NetworkUsage.downloadSpeed ?? 0)
            colour: Colours.palette.onSecondaryContainer
            slot: root.rateSlot
        }

        Metric {
            icon: "arrow_upward"
            value: root.rateText(NetworkUsage.uploadSpeed ?? 0)
            colour: Colours.palette.secondary
            slot: root.rateSlot
        }
    }

    component Metric: RowLayout {
        id: metric

        required property string icon
        required property string value
        required property color colour
        required property real slot

        spacing: Tokens.spacing.extraSmall

        MaterialIcon {
            Layout.alignment: Qt.AlignVCenter
            animate: true
            text: metric.icon
            color: metric.colour
            fontStyle: Tokens.font.icon.builders.medium.build()
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: Math.ceil(metric.slot)
            horizontalAlignment: Text.AlignLeft
            text: metric.value
            color: Colours.palette.onSurface
            font: root.numFont
        }
    }
}
