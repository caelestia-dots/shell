pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets

Item {
    id: root

    property string text
    property bool animate: false
    property alias color: glyph.color
    property alias grade: glyph.grade
    property alias horizontalAlignment: glyph.horizontalAlignment

    readonly property string image: text.startsWith("image:") ? text.slice(6) : ""
    readonly property string imageSource: {
        if (!image)
            return "";
        if (image.startsWith("/"))
            return `file://${image}`;
        return Quickshell.iconPath(image, true);
    }

    implicitWidth: imageSource ? picture.implicitWidth : glyph.implicitWidth
    implicitHeight: glyph.implicitHeight

    Behavior on text {
        enabled: root.animate

        SequentialAnimation {
            Anim {
                target: root
                property: "opacity"
                to: 0
                type: Anim.FastEffects
            }
            PropertyAction {}
            Anim {
                target: root
                property: "opacity"
                to: 1
                type: Anim.DefaultEffects
            }
        }
    }

    MaterialIcon {
        id: glyph

        anchors.centerIn: parent
        visible: !root.imageSource
        text: root.image ? "broken_image" : root.text
    }

    IconImage {
        id: picture

        anchors.centerIn: parent
        visible: false
        asynchronous: true
        implicitSize: {
            const size = Math.round(glyph.fontInfo.pixelSize * 0.85);
            return size + (Math.round(glyph.implicitWidth) - size) % 2;
        }
        source: root.imageSource
        layer.enabled: true
    }

    Rectangle {
        id: fill

        anchors.fill: picture
        visible: false
        color: glyph.color
        layer.enabled: true
    }

    MultiEffect {
        anchors.fill: picture
        visible: !!root.imageSource
        source: fill
        maskEnabled: true
        maskSource: picture
        maskThresholdMin: 0.5
        maskSpreadAtMin: 0.5
    }
}
