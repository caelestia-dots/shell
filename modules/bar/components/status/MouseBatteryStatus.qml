import QtQuick
import qs.components
import qs.services

Item {
    id: root

    required property color colour

    readonly property bool charging: MouseBattery.charging
    readonly property real level: MouseBattery.level
    readonly property color tint: !charging && level <= 0.2 ? Colours.palette.m3error : colour

    // Dimmed while the mouse is asleep and only the last known level is available
    opacity: MouseBattery.asleep ? 0.5 : 1
    visible: MouseBattery.known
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
