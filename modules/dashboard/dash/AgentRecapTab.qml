import QtQuick
import QtQuick.Layouts
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils

ColumnLayout {
    id: root

    readonly property var week: AgentSessions.recap(7)
    readonly property var cells: [
        {
            label: Tr.tr("Sessions"),
            value: week.sessions
        },
        {
            label: Tr.tr("Files"),
            value: week.files
        },
        {
            label: Tr.tr("Lines"),
            value: `+${week.add} −${week.del}`
        },
        {
            label: Tr.tr("Commands"),
            value: week.commands
        },
        {
            label: Tr.tr("Permissions"),
            value: week.permissions
        },
        {
            label: Tr.tr("Longest"),
            value: week.longest > 0 ? Tr.tr("%1 min").arg(Math.max(1, Math.round(week.longest / 60000))) : "–"
        }
    ]

    spacing: Tokens.spacing.small

    function share(): void {
        shareCard.active = true;
        shareCard.item.grabToImage(r => {
            const path = `${Paths.pictures}/coco-week-${new Date().toISOString().slice(0, 10)}.png`;
            if (r.saveToFile(path))
                Toaster.toast(Tr.tr("Recap saved"), Paths.shortenHome(path), "image", Toast.Success);
            else
                Toaster.toast(Tr.tr("Could not save recap"), Paths.shortenHome(path), "error", Toast.Error);
            shareCard.active = false;
        });
    }

    StyledText {
        Layout.fillWidth: true
        text: Tr.tr("Last 7 days")
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.body.builders.small.scale(0.9).build()
    }

    GridLayout {
        Layout.fillWidth: true
        columns: 3
        columnSpacing: Tokens.spacing.small
        rowSpacing: Tokens.spacing.small

        Repeater {
            model: root.cells

            StyledRect {
                id: cell

                required property var modelData

                Layout.fillWidth: true
                implicitHeight: col.implicitHeight + Tokens.padding.small * 2
                radius: Tokens.rounding.small
                color: Colours.tPalette.m3surfaceContainerHigh

                ColumnLayout {
                    id: col

                    anchors.centerIn: parent
                    spacing: 0

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: cell.modelData.value
                        font: Tokens.font.body.builders.medium.weight(Font.DemiBold).build()
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: cell.modelData.label
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.builders.small.scale(0.85).build()
                    }
                }
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        elide: Text.ElideRight
        visible: root.week.sessions > 0
        text: Tr.tr("Top agent %1 · top project %2 · busiest %3").arg(root.week.topAgent).arg(root.week.topProject || "–").arg(root.week.busiestDay)
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.body.builders.small.scale(0.85).build()
    }

    TextButton {
        visible: root.week.sessions > 0
        text: Tr.tr("Save recap image")
        type: TextButton.Tonal
        onClicked: root.share()
    }

    Loader {
        id: shareCard

        // 1080x1920 story-sized card, laid out off to the side only while it is being saved
        Layout.preferredHeight: 0
        active: false
        x: -2000

        sourceComponent: Rectangle {
            width: 1080
            height: 1920
            color: Colours.palette.m3surface

            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width - 160
                spacing: 48

                Item {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 320
                    implicitHeight: 320

                    BitMascot {
                        anchors.centerIn: parent
                        scale: 5
                    }
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Tr.tr("My coding week with Coco")
                    font.pointSize: 40
                    font.weight: Font.DemiBold
                }

                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: 32
                    rowSpacing: 32

                    Repeater {
                        model: root.cells

                        StyledRect {
                            id: big

                            required property var modelData

                            Layout.fillWidth: true
                            implicitHeight: 260
                            radius: 48
                            color: Colours.palette.m3surfaceContainerHigh

                            ColumnLayout {
                                anchors.centerIn: parent

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: big.modelData.value
                                    font.pointSize: 44
                                    font.weight: Font.DemiBold
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: big.modelData.label
                                    color: Colours.palette.m3onSurfaceVariant
                                    font.pointSize: 22
                                }
                            }
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: Tr.tr("Top agent %1 · top project %2").arg(root.week.topAgent).arg(root.week.topProject || "–")
                    color: Colours.palette.m3onSurfaceVariant
                    font.pointSize: 24
                }
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        visible: root.week.sessions === 0
        wrapMode: Text.Wrap
        text: Tr.tr("Nothing yet. Stats start counting from the first agent session; they stay on this machine.")
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.body.builders.small.scale(0.9).build()
    }
}
