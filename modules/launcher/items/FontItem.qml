pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.effects
import qs.modules.launcher.services

Item {
    id: root

    required property var modelData
    required property string role
    required property var screenState

    readonly property string family: modelData?.family ?? ""
    readonly property string styleName: modelData?.name ?? root.family
    readonly property string description: modelData?.description ?? ""
    readonly property bool mono: modelData?.mono ?? false
    readonly property var roleTuning: modelData?.tuning?.[root.role] ?? ({})
    readonly property real cardScale: roleTuning.cardScale ?? 1
    readonly property string suitabilityKind: modelData?.suitability?.[root.role]?.kind ?? ""
    readonly property string suitabilityLabel: {
        switch (root.suitabilityKind) {
        case "full-ui":
            return Tr.tr("FULL UI");
        case "display":
            return Tr.tr("DISPLAY");
        case "mono-ui":
            return Tr.tr("MONO UI");
        case "custom":
            return Tr.tr("CUSTOM");
        case "mono":
            return Tr.tr("MONO");
        default:
            return root.mono ? Tr.tr("MONO") : Tr.tr("FULL UI");
        }
    }
    readonly property string familyLine: {
        const body = modelData?.roles?.body;
        return body && body !== root.family ? `${root.family} + ${body}` : root.family;
    }
    readonly property bool isCurrent: Fonts.currentStyleForRole(root.role) === (modelData?.id ?? "")

    scale: 0.5
    opacity: 0
    z: PathView.z ?? 0 // qmllint disable missing-property

    Component.onCompleted: {
        scale = Qt.binding(() => PathView.isCurrentItem ? 1 : PathView.onPath ? 0.82 : 0);
        opacity = Qt.binding(() => PathView.onPath ? 1 : 0);
    }

    implicitWidth: card.width + Tokens.padding.medium * 2
    implicitHeight: card.height + Tokens.padding.large * 2

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: {
            if (!root.modelData)
                return;
            Fonts.setFont(root.role, root.modelData);
            if (root.screenState)
                root.screenState.launcher = false;
        }
    }

    Elevation {
        anchors.fill: card
        radius: card.radius
        opacity: root.PathView.isCurrentItem ? 1 : 0
        level: 4

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    ClipRect {
        id: card

        anchors.centerIn: parent
        color: Colours.tPalette.surfaceContainer
        radius: Tokens.rounding.large

        implicitWidth: 340
        implicitHeight: 160

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.medium
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: root.styleName
                    color: Colours.palette.onSurface
                    renderType: Text.QtRendering
                    font.family: root.family
                    font.pointSize: Math.max(8, Tokens.font.label.medium.pointSize * root.cardScale)
                    font.weight: Tokens.font.label.medium.weight
                    elide: Text.ElideRight
                    Layout.alignment: Qt.AlignVCenter
                }

                StyledRect {
                    id: suitabilityBadge

                    visible: root.suitabilityLabel.length > 0
                    color: Colours.tPalette.secondaryContainer
                    radius: Tokens.rounding.full
                    implicitWidth: suitabilityText.implicitWidth + Tokens.padding.medium * 2
                    implicitHeight: suitabilityText.implicitHeight + Tokens.padding.extraSmall
                    Layout.alignment: Qt.AlignVCenter

                    StyledText {
                        id: suitabilityText

                        anchors.centerIn: parent
                        text: root.suitabilityLabel
                        color: Colours.palette.onSecondaryContainer
                        renderType: Text.QtRendering
                        font.family: root.family
                        font.pointSize: Math.max(7, Tokens.font.label.small.pointSize * root.cardScale)
                        font.weight: Tokens.font.label.small.weight
                    }
                }

                MaterialIcon {
                    id: checkIcon

                    visible: root.isCurrent
                    text: "check"
                    color: Colours.palette.primary
                    fontStyle: Tokens.font.icon.small
                    Layout.alignment: Qt.AlignVCenter
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: Tr.trMarked(root.description)
                color: Colours.palette.onSurfaceVariant
                renderType: Text.QtRendering
                font.family: root.family
                font.pointSize: Math.max(8, Tokens.font.label.small.pointSize * root.cardScale)
                font.weight: Tokens.font.label.small.weight
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.familyLine
                color: Colours.palette.primary
                renderType: Text.QtRendering
                font.family: root.family
                font.pointSize: Math.max(8, Tokens.font.label.small.pointSize * root.cardScale)
                font.weight: Tokens.font.label.small.weight
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.mono ? 'const font = "Mono";' : "The quick brown fox"
                color: Colours.palette.onSurface
                renderType: Text.QtRendering
                font.family: root.family
                font.pointSize: (root.mono ? 18 : 20) * root.cardScale
                font.weight: Font.Medium
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.mono ? "0123456789 {} => fn()" : "jumps over the lazy dog"
                color: Colours.palette.onSurfaceVariant
                renderType: Text.QtRendering
                font.family: root.family
                font.pointSize: 13 * root.cardScale
                elide: Text.ElideRight
            }
        }
    }

    StyledRect {
        anchors.fill: card
        color: "transparent"
        radius: card.radius
        border.width: root.isCurrent ? 2 : 1
        border.color: root.isCurrent ? Colours.palette.primary : Qt.alpha(Colours.palette.outlineVariant, 0.4)
    }

    Behavior on scale {
        Anim {}
    }

    Behavior on opacity {
        Anim {
            type: Anim.DefaultEffects
        }
    }
}
