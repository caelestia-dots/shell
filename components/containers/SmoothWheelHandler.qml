import QtQuick
import Caelestia.Config

// Unified vertical wheel and touchpad scrolling for Flickable and ListView.
// - Wayland touchpads (pixelDelta): direct 1:1 finger tracking with bounded OutCubic inertial
//   glide on finger lift (skips synthetic inertia if the compositor sends Qt.ScrollMomentum).
// - Mouse wheels & TrackPoints (angleDelta): linear pixel steps with short smooth accumulation.
// - Passes through to parent scrollables when non-scrollable or already at scroll boundaries.
WheelHandler {
    id: root

    required property Flickable flickable
    property bool horizontalOnly: flickable.flickableDirection === Flickable.HorizontalFlick
    property real pixelScale: 1.35
    property real wheelStep: 80
    property real deceleration: 2400
    property real maxGlideDistance: 1400

    property bool _hadPixelGesture: false
    property real _velocity: 0
    property double _lastPixelMs: 0

    readonly property NumberAnimation scrollAnim: NumberAnimation {
        target: root.flickable
        property: "contentY"
        easing.type: Easing.OutCubic
    }

    readonly property Connections dragWatcher: Connections {
        function onDraggingChanged(): void {
            if (root.flickable.dragging) {
                root.scrollAnim.stop();
                root._hadPixelGesture = false;
                root._velocity = 0;
            }
        }

        target: root.flickable
    }

    function minY(): real {
        return root.flickable.originY - root.flickable.topMargin;
    }

    function maxY(): real {
        const lo = root.minY();
        return Math.max(lo, root.flickable.originY + root.flickable.contentHeight + root.flickable.bottomMargin - root.flickable.height);
    }

    function launchInertia(): void {
        if (!root._hadPixelGesture)
            return;
        root._hadPixelGesture = false;

        const vel = root._velocity;
        const age = Date.now() - root._lastPixelMs;
        root._velocity = 0;

        if (Math.abs(vel) <= 150 || age > 110)
            return;

        const lo = root.minY();
        const hi = root.maxY();
        if (hi <= lo)
            return;

        const rawDist = (vel * Math.abs(vel)) / (2 * root.deceleration);
        const dist = Math.max(-root.maxGlideDistance, Math.min(root.maxGlideDistance, rawDist));
        const target = Math.max(lo, Math.min(hi, root.flickable.contentY + dist));
        if (Math.abs(target - root.flickable.contentY) < 1)
            return;

        root.scrollAnim.stop();
        root.scrollAnim.duration = Math.max(160, Math.min(550, Math.round((Math.abs(vel) / root.deceleration) * 1000)));
        root.scrollAnim.from = root.flickable.contentY;
        root.scrollAnim.to = target;
        root.scrollAnim.start();
    }

    enabled: root.flickable.interactive
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    orientation: Qt.Vertical
    target: null
    activeTimeout: 0.06

    onActiveChanged: {
        if (!active)
            root.launchInertia();
    }

    onWheel: event => {
        if (root.horizontalOnly) {
            event.accepted = false;
            return;
        }

        const lo = root.minY();
        const hi = root.maxY();
        if (hi <= lo) {
            event.accepted = false;
            return;
        }

        const phase = event.phase ?? 0;
        // Qt.ScrollEnd (3): finger lifted, launch inertial glide immediately.
        if (phase === 3) {
            event.accepted = true;
            root.launchInertia();
            return;
        }

        const hasPixel = event.pixelDelta.y !== 0;
        const delta = hasPixel ? -event.pixelDelta.y * root.pixelScale : -(event.angleDelta.y / 120) * root.wheelStep;
        if (delta === 0) {
            event.accepted = false;
            return;
        }

        // Let nested parent scrollables take over when already at an edge and scrolling outward.
        if ((delta < 0 && root.flickable.contentY <= lo + 0.5) || (delta > 0 && root.flickable.contentY >= hi - 0.5)) {
            root._hadPixelGesture = false;
            root._velocity = 0;
            event.accepted = false;
            return;
        }

        event.accepted = true;
        root.flickable.cancelFlick();

        if (hasPixel) {
            root.scrollAnim.stop();
            // Qt.ScrollMomentum (4): compositor/OS already supplies momentum, apply directly.
            if (phase === 4) {
                root._hadPixelGesture = false;
                root._velocity = 0;
            } else {
                const now = Date.now();
                const dt = root._lastPixelMs > 0 ? Math.max(4, Math.min(80, now - root._lastPixelMs)) : 16;
                const instantVel = delta / (dt / 1000);
                root._velocity = root._hadPixelGesture && (now - root._lastPixelMs < 80) ? root._velocity * 0.35 + instantVel * 0.65 : instantVel;
                root._lastPixelMs = now;
                root._hadPixelGesture = true;
            }
            root.flickable.contentY = Math.max(lo, Math.min(hi, root.flickable.contentY + delta));
        } else {
            root._hadPixelGesture = false;
            root._velocity = 0;
            const base = root.scrollAnim.running ? root.scrollAnim.to : root.flickable.contentY;
            const target = Math.max(lo, Math.min(hi, base + delta));
            root.scrollAnim.stop();
            root.scrollAnim.duration = Tokens.anim.durations.small;
            root.scrollAnim.from = root.flickable.contentY;
            root.scrollAnim.to = target;
            root.scrollAnim.start();
        }
    }
}
