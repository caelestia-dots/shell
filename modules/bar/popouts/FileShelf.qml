pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    required property ShellScreen screen

    implicitWidth: Math.min(300, screen.width / 2)
    implicitHeight: layout.implicitHeight

    ColumnLayout {
        id: layout

        anchors.fill: parent
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true

            StyledText {
                Layout.fillWidth: true
                text: Tr.tr("File shelf")
                font: Tokens.font.title.small
            }

            TextButton {
                type: TextButton.Text
                text: Tr.tr("Clear shelf")
                disabled: list.count === 0
                onClicked: FileShelfModel.clear()
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: list.count === 0
            wrapMode: Text.WordWrap
            text: Tr.tr("Drop files or folders here")
            color: dropArea.containsDrag ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
        }

        ListView {
            id: list

            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(contentHeight, root.screen.height / 2)
            visible: count > 0
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            spacing: Tokens.spacing.small
            model: FileShelfModel

            ScrollBar.vertical: StyledScrollBar {
                id: scrollBar

                flickable: list
            }

            delegate: RowLayout {
                id: entry

                required property url fileUrl
                required property string fileName
                required property string filePath
                required property bool isFolder
                required property bool missing

                width: list.width - scrollBar.implicitWidth

                StyledRect {
                    id: fileButton

                    Layout.fillWidth: true
                    implicitHeight: fileInfo.implicitHeight + Tokens.padding.small * 2
                    radius: Tokens.rounding.medium
                    color: Colours.tPalette.m3surfaceContainer

                    Accessible.role: Accessible.Button
                    Accessible.name: entry.fileName
                    Accessible.description: entry.missing ? Tr.tr("File no longer available") : entry.filePath
                    Accessible.onPressAction: FileShelfModel.open(entry.fileUrl)

                    StateLayer {
                        disabled: entry.missing
                        onClicked: FileShelfModel.open(entry.fileUrl)
                    }

                    RowLayout {
                        id: fileInfo

                        anchors.fill: parent
                        anchors.margins: Tokens.padding.small
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            text: entry.missing ? "warning" : entry.isFolder ? "folder" : "draft"
                            color: entry.missing ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            StyledText {
                                Layout.fillWidth: true
                                text: entry.fileName
                                textFormat: Text.PlainText
                                elide: Text.ElideMiddle
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: entry.missing ? Tr.tr("File no longer available") : entry.filePath
                                textFormat: Text.PlainText
                                elide: Text.ElideLeft
                                font: Tokens.font.body.small
                                color: Colours.palette.m3onSurfaceVariant
                            }
                        }
                    }

                    DragHandler {
                        target: null
                        enabled: !entry.missing
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onActiveChanged: {
                            if (active)
                                FileShelfModel.startDrag(entry.fileUrl, fileButton.QsWindow.window);
                        }
                    }
                }

                IconButton {
                    type: IconButton.Text
                    icon: "close"
                    Accessible.role: Accessible.Button
                    Accessible.name: Tr.tr("Remove from shelf")
                    Accessible.onPressAction: clicked()
                    onClicked: FileShelfModel.remove(entry.fileUrl)
                }
            }
        }
    }

    FileShelfDropArea {
        id: dropArea

        anchors.fill: parent
    }
}
