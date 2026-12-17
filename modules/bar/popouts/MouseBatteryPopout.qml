import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

ColumnLayout {
    spacing: Tokens.spacing.small

    StyledText {
        text: MouseBattery.known ? Tr.tr("%1: %2%").arg(MouseBattery.model || Tr.tr("Mouse")).arg(Math.round(MouseBattery.level * 100)) : Tr.tr("No mouse detected")
    }

    StyledText {
        visible: MouseBattery.known
        text: {
            if (MouseBattery.asleep)
                return Tr.tr("Asleep (last known level)");
            if (MouseBattery.fullyCharged)
                return Tr.tr("Fully charged");
            return MouseBattery.charging ? Tr.tr("Charging") : Tr.tr("Discharging");
        }
    }
}
