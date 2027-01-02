pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Caelestia.Components
import Caelestia.Config
import Caelestia.Scheme
import qs.components
import qs.components.containers
import qs.components.effects
import qs.services

LazyLoader {
    id: root

    property bool annotate
    property rect region
    property bool open
    property real contentOpacity: open ? 1 : 0

    signal saved(path: string)
    signal copied(path: string)
    signal failed
    signal unsupported
    signal cancelled

    onSaved: open = false
    onCopied: open = false
    onFailed: open = false
    onUnsupported: open = false
    onCancelled: open = false

    // If cancelled while loading, unload as soon as the session is ready.
    activeAsync: contentOpacity > 0 || loading

    Behavior on contentOpacity {
        Anim {
            type: Anim.SlowEffects
        }
    }

    Scope {
        id: scope

        readonly property CaptureState cState: CaptureState {
            annotate: root.annotate
            annotating: root.region.width > 0 && root.region.height > 0
            selection.empty: !(root.region.width > 0 && root.region.height > 0)
            selection.start: Qt.point(root.region.x, root.region.y)
            selection.end: Qt.point(root.region.x + root.region.width, root.region.y + root.region.height)
            Component.onCompleted: open = Qt.binding(() => root.open)

            onCancelled: root.cancelled()
        }

        CaptureSession {
            id: captureSession

            document.font: Tokens.font.body.medium
            document.color: Colours.palette.error
            document.backgroundColor: Colours.palette.surface
            document.textPadding: TokenConfig.appearance.padding.small
            document.radius: TokenConfig.appearance.rounding.small

            onSaved: path => root.saved(path)
            onCopied: path => root.copied(path)
            onSaveFailed: root.failed()
            onCopyFailed: root.failed()
            onUnsupported: root.unsupported()
        }

        Variants {
            model: Screens.screens

            StyledWindow {
                id: win

                required property ShellScreen modelData

                anchors.left: true
                anchors.right: true
                anchors.top: true
                anchors.bottom: true

                screen: modelData
                name: "capture-overlay"
                animType: StyledWindow.NoAnim
                WlrLayershell.exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
                mask: root.open ? null : empty

                Region {
                    id: empty
                }

                CaptureSurface {
                    anchors.fill: parent
                    cState: scope.cState
                    screen: win.modelData
                    session: captureSession
                    contentOpacity: root.contentOpacity
                }

                InvertedCorners {
                    anchors.fill: parent
                    radius: Config.border.screenRounding * (ShellState.componentsFor(win.modelData)?.rootWindow?.roundingScale ?? 0)
                }
            }
        }
    }
}
