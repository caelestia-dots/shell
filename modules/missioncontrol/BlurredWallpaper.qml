import QtQuick
import QtQuick.Effects
import qs.services

// The static wallpaper plus a hidden blurred copy for thumbnails to sample
Item {
    id: root

    property alias asynchronous: image.asynchronous
    property int sourceWidth: 0
    property int sourceHeight: Math.ceil(height)

    readonly property bool ready: !MissionControlState.wallpaperIsVideo && image.status === Image.Ready
    readonly property Item sharp: image
    readonly property Item blurred: ready ? effect : null

    Image {
        id: image

        anchors.fill: parent
        visible: root.ready
        source: MissionControlState.wallpaperIsVideo ? "" : MissionControlState.wallpaperUrl
        sourceSize.width: root.sourceWidth
        sourceSize.height: root.sourceHeight
        fillMode: Image.PreserveAspectCrop
        cache: true
        asynchronous: true
    }

    MultiEffect {
        id: effect

        anchors.fill: parent
        visible: false
        source: image
        blurEnabled: true
        blur: 1
        blurMax: 32
        autoPaddingEnabled: false
    }
}
