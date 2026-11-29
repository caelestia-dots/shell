import QtQuick
import Quickshell.Services.UPower
import qs.components
import qs.services

Item {
    id: root

    required property color colour

    // First connected mouse reported by UPower (e.g. Logitech HID++ receivers)
    readonly property UPowerDevice device: UPower.devices.values.find(d => d.type === UPowerDeviceType.Mouse && d.isPresent) ?? null
    readonly property bool charging: device ? [UPowerDeviceState.Charging, UPowerDeviceState.FullyCharged, UPowerDeviceState.PendingCharge].includes(device.state) : false
    readonly property real level: device ? Math.max(0, Math.min(1, device.percentage)) : 0
    readonly property color tint: device && !charging && level <= 0.2 ? Colours.palette.m3error : colour

    visible: device !== null
    implicitWidth: outline.implicitWidth
    implicitHeight: outline.implicitHeight

    // Empty mouse shape
    MaterialIcon {
        id: outline

        anchors.centerIn: parent
        text: "mouse"
        color: Qt.alpha(root.tint, 0.4)
        fill: 0
    }

    // Filled mouse, revealed from the bottom up to the charge level
    Item {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        // The glyph's body spans roughly 8%-92% of the icon box, so map the level onto that
        height: parent.height * (0.08 + 0.84 * root.level)
        clip: true

        Behavior on height {
            Anim {}
        }

        MaterialIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            text: "mouse"
            color: root.tint
            fill: 1
        }
    }

    // Charging indicator
    MaterialIcon {
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.rightMargin: -width / 3
        anchors.topMargin: -height / 4
        visible: root.charging
        text: "bolt"
        color: root.tint
        fill: 1
        font.pointSize: outline.font.pointSize * 0.55
    }
}
