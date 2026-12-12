pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.components

Loader {
    id: root

    required property real radius
    property color color: "black"

    asynchronous: true
    active: radius > 0

    sourceComponent: Item {
        Corner {
            anchors.top: parent.top
            anchors.left: parent.left
        }

        Corner {
            anchors.top: parent.top
            anchors.right: parent.right
            rotation: 90
        }

        Corner {
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            rotation: 180
        }

        Corner {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            rotation: 270
        }
    }

    Behavior on color {
        CAnim {}
    }

    component Corner: Shape {
        implicitWidth: root.radius
        implicitHeight: root.radius
        preferredRendererType: Shape.CurveRenderer
        asynchronous: true

        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillColor: root.color

            PathLine {
                x: root.radius
                y: 0
            }
            PathArc {
                x: 0
                y: root.radius
                radiusX: root.radius
                radiusY: root.radius
                direction: PathArc.Counterclockwise
            }
        }
    }
}
