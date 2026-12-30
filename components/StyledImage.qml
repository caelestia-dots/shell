import QtQuick
import Quickshell
import qs.utils

Item {
    id: root

    enum ImageType {
        Image,
        Icon
    }

    property int type: StyledImage.Image
    property real implicitSize

    property url source
    property alias sourceSize: image.sourceSize
    property alias fillMode: image.fillMode
    property alias retainWhileLoading: image.retainWhileLoading
    readonly property alias status: image.status
    readonly property alias backer: image
    readonly property alias loadedSource: image.loadedSource

    // Skip dpr scale on image providers or scalable images
    readonly property real sourceScale: /^image:\/\/|\.(svgz?|pdf)$/i.test(actualSource) ? 1 : ((QsWindow.window as QsWindow)?.devicePixelRatio ?? 1)
    readonly property string actualSource: {
        const src = source.toString();

        // image://icon/ with a file path instead of a named icon
        if (src.startsWith("image://icon//")) {
            const [path, fallback] = src.split("?fallback=");
            if (fallback && src === failedSource)
                return `image://icon/${fallback}`;
            return src.replace("image://icon/", "file://").split("?")[0];
        }

        // Icons in the form image://icon/<name>?path=<path>
        if (src.startsWith("image://icon/") && src.includes("?path=")) {
            const [name, path] = src.split("?path=");
            const file = name.slice("image://icon/".length);
            const themed = Quickshell.iconPath(file, true);
            return themed || Paths.toLocalFile(`${path}/${file}`);
        }

        return src;
    }
    property string failedSource

    onSourceChanged: failedSource = ""
    onActualSourceChanged: {
        image.asynchronous = !actualSource.startsWith("image://");
        image.source = actualSource.replace(/#/g, "%23");
    }

    implicitWidth: implicitSize || (image.implicitWidth / sourceScale)
    implicitHeight: implicitSize || (image.implicitHeight / sourceScale)

    Image {
        id: image

        property url loadedSource
 
        anchors.fill: parent
        fillMode: root.type === StyledImage.Image ? Image.PreserveAspectCrop : Image.PreserveAspectFit
        sourceSize: Qt.size(root.width * root.sourceScale, root.height * root.sourceScale)

        onStatusChanged: {
            // sourceChanged can fire while status still describes the previous image.
            loadedSource = status === Image.Ready ? source : "";
            if (status === Image.Error)
                root.failedSource = root.source.toString();
        }
    }
}
