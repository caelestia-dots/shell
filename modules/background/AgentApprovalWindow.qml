pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.components.containers
import qs.services
import "../dashboard/dash"

// Pops the oldest pending agent approval over whatever app has focus; stays away during a focus session.
Variants {
    model: Screens.screens

    StyledWindow {
        id: win

        required property ShellScreen modelData

        readonly property var approval: AgentSessions.approvals[0]
        readonly property int approvalId: approval?.id ?? 0
        readonly property bool open: approvalId > 0 && !Bit.focusing && modelData.name === (Hypr.focusedMonitor?.name ?? Screens.screens[0]?.name)

        screen: modelData
        name: "agent-approval"
        visible: open
        onApprovalIdChanged: {
            if (card.item)
                card.item.picks = ({});
            if (open)
                Bit.play("ask");
        }

        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore
        anchors.top: true
        margins.top: 24
        implicitWidth: 436
        implicitHeight: Math.max(card.item?.implicitHeight ?? 1, 64)

        RowLayout {
            anchors.fill: parent
            spacing: 12

            BitMascot {
                Layout.alignment: Qt.AlignTop
                Layout.preferredWidth: implicitWidth
                Layout.preferredHeight: implicitHeight
            }

            Loader {
                id: card

                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                Layout.preferredHeight: item?.implicitHeight ?? 0
                active: win.open

                sourceComponent: AgentApproval {
                    approval: win.approval
                    queued: AgentSessions.approvals.length - 1
                }
            }
        }
    }
}
