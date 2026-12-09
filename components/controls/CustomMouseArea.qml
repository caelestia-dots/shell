import QtQuick

MouseArea {
    property int scrollAccumulated: 0

    function scrollDelta(event: WheelEvent): int {
        return event.angleDelta.y;
    }

    function onWheel(event: WheelEvent): void {
    }

    onWheel: event => {
        const delta = scrollDelta(event);
        if (delta === 0)
            return;

        // Update accumulated scroll
        if (Math.sign(delta) !== Math.sign(scrollAccumulated))
            scrollAccumulated = 0;
        scrollAccumulated += delta;

        // Trigger handler and reset if above threshold
        if (Math.abs(scrollAccumulated) >= 120) {
            onWheel(event);
            scrollAccumulated = 0;
        }
    }
}
