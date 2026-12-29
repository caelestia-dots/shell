pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.services

ColumnLayout {
    id: root

    required property var client
    property bool moveToWsExpanded

    // The matching grid is needed whenever numbering is managed (auto
    // compaction folds decade-grid targets back down) or the overview's
    // per-monitor model is active; the decade grid remains for full vanilla,
    // where created IDs stay put.
    readonly property bool smartWs: GlobalConfig.missionControl.enabled || GlobalConfig.missionControl.dynamicWorkspaces
    readonly property var group: {
        if (!root.smartWs)
            return null;
        const monName = String(root.client?.workspace?.monitor?.name ?? "");
        return WorkspaceGroups.groups.find(g => g.name === monName) ?? null;
    }

    // Only a no-op with auto compaction on, where the emptied source closes up
    // and compaction renumbers the window back where it was; under vanilla
    // numbering it is a real "next workspace", so the chip stays.
    readonly property bool aloneOnLastWs: {
        const wss = root.group?.workspaces ?? [];
        const clientWs = String(root.client?.workspace?.address ?? "");
        return wss.length > 0 && clientWs === wss[wss.length - 1] && Hypr.toplevelsForWs(clientWs).length === 1;
    }

    // First free ID above the group's own max, skipping IDs held anywhere else,
    // so the new workspace appends to this monitor's strip and never steals a
    // number from another monitor. Not WorkspaceGroups.nextFreeId(), which uses
    // the global max and would jump past other monitors' numbers.
    readonly property int newWsId: {
        if (!root.smartWs)
            return 0;
        const own = (root.group?.workspaces ?? []).map(Number).filter(n => n > 0);
        if (own.length === 0)
            return 0;
        const taken = new Set(Array.from(Hypr.workspaces?.values ?? []).map(w => {
            const n = Number(w?.address);
            return n > 0 && !Hypr.isSpecialWorkspace(w) ? n : 0;
        }));
        let id = Math.max(...own) + 1;
        while (id < 10000 && taken.has(id))
            id++;
        return id < 10000 ? id : 0;
    }

    anchors.fill: parent
    spacing: Tokens.spacing.small

    RowLayout {
        Layout.topMargin: Tokens.padding.large
        Layout.leftMargin: Tokens.padding.large
        Layout.rightMargin: Tokens.padding.large

        spacing: Tokens.spacing.medium

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Move to workspace")
            elide: Text.ElideRight
        }

        StyledRect {
            color: Colours.palette.primary
            radius: Tokens.rounding.medium

            implicitWidth: moveToWsIcon.implicitWidth + Tokens.padding.small
            implicitHeight: moveToWsIcon.implicitHeight + Tokens.padding.extraSmall

            StateLayer {
                color: Colours.palette.onPrimary
                onClicked: root.moveToWsExpanded = !root.moveToWsExpanded
            }

            MaterialIcon {
                id: moveToWsIcon

                anchors.centerIn: parent

                animate: true
                text: root.moveToWsExpanded ? "expand_more" : "keyboard_arrow_right"
                color: Colours.palette.onPrimary
                fontStyle: Tokens.font.icon.large
            }
        }
    }

    GridLayout {
        id: wsGrid

        Layout.fillWidth: true
        Layout.leftMargin: Tokens.padding.large
        Layout.rightMargin: Tokens.padding.large
        Layout.bottomMargin: root.moveToWsExpanded ? Tokens.spacing.medium : 0
        Layout.preferredHeight: root.moveToWsExpanded ? implicitHeight : 0
        opacity: root.moveToWsExpanded ? 1 : 0
        clip: true

        rowSpacing: Tokens.spacing.small
        columnSpacing: Tokens.spacing.small
        columns: 5

        Behavior on Layout.bottomMargin {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on Layout.preferredHeight {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Repeater {
            model: root.smartWs ? 0 : 10

            WButton {
                required property int index
                readonly property int wsId: Math.floor((Math.max(1, Hypr.activeWsNumber) - 1) / 10) * 10 + index + 1
                readonly property bool isCurrent: root.client?.workspace?.address === String(wsId)

                onClicked: {
                    Hypr.dispatch(`hl.dsp.window.move({ window = "address:0x${root.client?.address}", workspace = "${wsId}", follow = true })`);
                }

                color: isCurrent ? Colours.tPalette.surfaceContainerHighest : Colours.palette.tertiaryContainer
                textColor: isCurrent ? Colours.palette.onSurface : Colours.palette.onTertiaryContainer
                text: wsId
                disabled: isCurrent
            }
        }

        Repeater {
            model: root.smartWs ? root.group?.workspaces ?? [] : []

            WButton {
                required property string modelData

                readonly property string wsId: modelData
                readonly property bool isCurrent: root.client?.workspace?.address === wsId

                onClicked: {
                    if (root.client)
                        Hypr.moveWindowToWorkspace(root.client.address, wsId, true);
                }

                color: isCurrent ? Colours.tPalette.surfaceContainerHighest : Colours.palette.tertiaryContainer
                textColor: isCurrent ? Colours.palette.onSurface : Colours.palette.onTertiaryContainer
                text: WorkspaceGroups.labelFor(wsId)
                disabled: isCurrent
            }
        }

        WButton {
            visible: root.smartWs && root.newWsId > 0 && (GlobalConfig.missionControl.dynamicWorkspaces || !root.aloneOnLastWs)
            text: Tr.tr("New")

            onClicked: {
                if (root.client && root.newWsId > 0)
                    Hypr.moveWindowToWorkspace(root.client.address, root.newWsId, true);
            }

            color: Colours.palette.tertiaryContainer
            textColor: Colours.palette.onTertiaryContainer
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Tokens.padding.large
        Layout.rightMargin: Tokens.padding.large
        Layout.bottomMargin: Tokens.padding.large

        spacing: root.client?.lastIpcObject.floating ? Tokens.spacing.medium : Tokens.spacing.small

        WButton {
            color: Colours.palette.secondaryContainer
            textColor: Colours.palette.onSecondaryContainer
            text: root.client?.lastIpcObject.floating ? Tr.tr("Tile") : Tr.tr("Float")
            onClicked: Hypr.dispatch(`hl.dsp.window.float({ window = "address:0x${root.client?.address}" })`)
        }

        Loader {
            asynchronous: true
            active: root.client?.lastIpcObject.floating ?? false
            Layout.fillWidth: active
            Layout.leftMargin: active ? 0 : -parent.spacing
            Layout.rightMargin: active ? 0 : -parent.spacing

            sourceComponent: WButton {
                color: Colours.palette.secondaryContainer
                textColor: Colours.palette.onSecondaryContainer
                text: root.client?.lastIpcObject.pinned ? Tr.tr("Unpin") : Tr.tr("Pin")
                onClicked: Hypr.dispatch(`hl.dsp.window.pin({ window = "address:0x${root.client?.address}" })`)
            }
        }

        WButton {
            color: Colours.palette.errorContainer
            textColor: Colours.palette.onErrorContainer
            text: Tr.tr("Kill")
            onClicked: Hypr.dispatch(`hl.dsp.window.kill({ window = "address:0x${root.client?.address}" })`)
        }
    }

    component WButton: StyledRect {
        property color textColor: Colours.palette.onSurface
        property alias disabled: stateLayer.disabled
        property alias text: label.text

        signal clicked

        radius: Tokens.rounding.medium

        Layout.fillWidth: true
        implicitHeight: label.implicitHeight + Tokens.padding.small

        StateLayer {
            id: stateLayer

            color: parent.textColor
            onClicked: parent.clicked()
        }

        StyledText {
            id: label

            anchors.centerIn: parent

            animate: true
            color: parent.textColor
            font: Tokens.font.body.medium
        }
    }
}
