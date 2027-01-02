pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.effects

// One line of text that slides back and forth, with faded edges, when it doesn't fit
Item {
    id: root

    required property string text
    property bool running

    readonly property bool overflowing: titleText.implicitWidth > width
    readonly property real fadeWidth: Math.min(width / 4, Tokens.spacing.large)

    implicitHeight: titleText.implicitHeight
    clip: true

    layer.enabled: overflowing
    layer.effect: Mask {
        maskSource: fadeMask
    }

    Item {
        id: fadeMask

        anchors.fill: parent
        visible: false
        layer.enabled: true

        Rectangle {
            anchors.fill: parent

            gradient: Gradient {
                orientation: Gradient.Horizontal

                GradientStop {
                    position: 0
                    color: Qt.rgba(0, 0, 0, titleText.x < -0.5 ? 0 : 1)
                }
                GradientStop {
                    position: root.width > 0 ? root.fadeWidth / root.width : 0
                    color: Qt.rgba(0, 0, 0, 1)
                }
                GradientStop {
                    position: root.width > 0 ? 1 - root.fadeWidth / root.width : 1
                    color: Qt.rgba(0, 0, 0, 1)
                }
                GradientStop {
                    position: 1
                    color: Qt.rgba(0, 0, 0, titleText.x + titleText.implicitWidth > root.width + 0.5 ? 0 : 1)
                }
            }
        }
    }

    StyledText {
        id: titleText

        anchors.verticalCenter: parent.verticalCenter
        // Keeps the first glyph clear of the clip and mask edge
        leftPadding: Tokens.spacing.extraSmall / 2
        text: root.text
        color: Colours.palette.onSurface
        font: Tokens.font.body.medium
    }

    SequentialAnimation {
        id: slideAnim

        running: root.running && root.overflowing
        loops: Animation.Infinite

        onRunningChanged: {
            if (!running) {
                titleText.x = 0;
                titleText.opacity = 1;
            }
        }

        PauseAnimation {
            duration: Tokens.anim.durations.large
        }
        NumberAnimation {
            target: titleText
            property: "x"
            from: 0
            to: -(titleText.implicitWidth - root.width)
            duration: Math.max(Tokens.anim.durations.large * 6, (titleText.implicitWidth - root.width) * 35)
            easing.type: Easing.InOutSine
        }
        NumberAnimation {
            target: titleText
            property: "opacity"
            to: 0
            duration: Tokens.anim.durations.normal
        }
        PropertyAction {
            target: titleText
            property: "x"
            value: 0
        }
        NumberAnimation {
            target: titleText
            property: "opacity"
            to: 1
            duration: Tokens.anim.durations.normal
        }
        PauseAnimation {
            duration: Tokens.anim.durations.large
        }
    }
}
