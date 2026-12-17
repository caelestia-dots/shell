pragma ComponentBehavior: Bound

import QtQuick
import M3Shapes
import Caelestia
import Caelestia.Config
import Caelestia.Multimedia
import qs.components
import qs.components.effects
import qs.services
import qs.utils
import qs.modules.lock

Item {
    id: root

    required property int centerWidth
    required property Pam pam
    readonly property color bgColour: Colours.tPalette.m3surfaceContainerHighest

    // Face auth feedback
    readonly property bool scanning: pam.face.active
    readonly property bool animate: Tokens.anim.durations.scale > 0
    property bool succeeded
    property bool failed

    implicitWidth: Math.round(centerWidth * 0.7)
    implicitHeight: {
        CUtils.dependency(shape.height); // Force update when shape height changes
        return shape.pathBounds().height;
    }

    transform: Translate {
        id: shakeOffset
    }

    Connections {
        function onSucceeded(): void {
            root.failed = false;
            root.succeeded = true;
        }

        function onTriesChanged(): void {
            // Reset to 0 when the lock is re-secured, so only react to new failures
            if (root.pam.face.tries === 0)
                return;

            root.failed = true;
            failReset.restart();
            if (root.animate)
                shakeAnim.restart();
        }

        target: root.pam.face
    }

    Connections {
        function onSecureChanged(): void {
            if (root.pam.lock.secure) {
                root.succeeded = false;
                root.failed = false;
            }
        }

        target: root.pam.lock
    }

    Timer {
        id: failReset

        interval: Tokens.anim.durations.extraLarge * 2
        onTriggered: root.failed = false
    }

    // Halo behind the picture: rotates and pulses while scanning, settles into a circle on success
    // and flashes the error colour on failure
    MaterialShape {
        id: halo

        readonly property bool shown: root.scanning || root.succeeded || root.failed

        anchors.centerIn: parent
        implicitSize: root.implicitWidth * 1.14

        shape: root.succeeded ? MaterialShape.Circle : MaterialShape.Cookie12Sided
        color: root.failed ? Colours.palette.m3error : Colours.palette.m3primary
        opacity: shown ? 1 : 0
        scale: shown ? 1 : 0.9

        animationEasing: Tokens.anim.expressiveDefaultSpatial
        animationDuration: Tokens.anim.durations.expressiveDefaultSpatial * Tokens.anim.durations.scale

        onShownChanged: {
            if (!shown)
                rotation = 0;
        }

        Behavior on color {
            CAnim {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }

        Behavior on scale {
            enabled: !pulseAnim.running

            Anim {}
        }

        RotationAnimator on rotation {
            running: root.scanning && root.animate
            loops: Animation.Infinite
            from: 0
            to: 360
            duration: 8000
        }

        SequentialAnimation on scale {
            id: pulseAnim

            running: root.scanning && root.animate
            loops: Animation.Infinite
            alwaysRunToEnd: true

            Anim {
                to: 1.05
                duration: Tokens.anim.durations.extraLarge
                easing: Tokens.anim.standard
            }
            Anim {
                to: 1
                duration: Tokens.anim.durations.extraLarge
                easing: Tokens.anim.standard
            }
        }
    }

    MaterialShape {
        id: shape

        anchors.centerIn: parent
        implicitSize: root.implicitWidth

        shape: MaterialShape.ClamShell
        color: Qt.alpha(root.bgColour, 1)
        opacity: root.bgColour.a
        layer.enabled: true
    }

    MaterialIcon {
        anchors.centerIn: parent

        text: "person"
        color: Colours.palette.m3onSurfaceVariant
        fontStyle: Tokens.font.icon.size(root.centerWidth / 4).build()
        visible: !pfp.ready
    }

    Visual {
        id: pfp

        anchors.fill: shape
        source: `${Paths.home}/.face`

        layer.enabled: true
        layer.effect: Mask {
            maskSource: shape
        }
    }

    // Success check over the picture
    MaterialShape {
        anchors.centerIn: parent
        implicitSize: root.implicitWidth * 0.45

        shape: MaterialShape.Circle
        color: Colours.palette.m3primary
        scale: root.succeeded ? 1 : 0
        visible: scale > 0

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }

        MaterialIcon {
            anchors.centerIn: parent

            text: "check"
            color: Colours.palette.m3onPrimary
            fontStyle: Tokens.font.icon.size(root.centerWidth / 6).build()
        }
    }

    SequentialAnimation {
        id: shakeAnim

        readonly property real amount: root.centerWidth * 0.04

        ShakeStep {
            to: -shakeAnim.amount
        }
        ShakeStep {
            to: shakeAnim.amount
        }
        ShakeStep {
            to: -shakeAnim.amount * 0.6
        }
        ShakeStep {
            to: shakeAnim.amount * 0.6
        }
        ShakeStep {
            to: 0
        }
    }

    component ShakeStep: Anim {
        target: shakeOffset
        property: "x"
        duration: Tokens.anim.durations.small / 2
        easing: Tokens.anim.standard
    }
}
