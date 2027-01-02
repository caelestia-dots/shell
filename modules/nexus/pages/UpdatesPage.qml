pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property string query: searchField.text.trim().toLowerCase()
    readonly property var filteredRepo: filterUpdates(SystemUpdates.repoUpdates, query)
    readonly property var filteredAur: filterUpdates(SystemUpdates.aurUpdates, query)
    readonly property var filteredFlatpak: filterUpdates(SystemUpdates.flatpakUpdates, query)

    function filterUpdates(list: var, q: string): var {
        if (!q)
            return list;
        return list.filter(item => {
            const nameMatch = (item.name ?? "").toLowerCase().includes(q);
            const idMatch = (item.id ?? "").toLowerCase().includes(q);
            return nameMatch || idMatch;
        });
    }

    function formattedLastChecked(): string {
        if (SystemUpdates.lastCheckedMs <= 0 || !SystemUpdates.lastChecked)
            return Tr.tr("Not checked yet");
        const fmt = Units.twelveHourClock ? "h:mm AP" : "HH:mm";
        return Tr.tr("Last checked: %1").arg(Tr.formatDateTime(SystemUpdates.lastChecked, fmt));
    }

    title: Tr.tr("Updates")
    Component.onCompleted: SystemUpdates.checkIfStale()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Summary card
        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: true
            implicitHeight: summaryLayout.implicitHeight + Tokens.padding.large * 2

            ColumnLayout {
                id: summaryLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: SystemUpdates.checking ? "sync" : SystemUpdates.totalCount > 0 ? "system_update_alt" : "check_circle"
                        color: SystemUpdates.totalCount > 0 ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                        fontStyle: Tokens.font.icon.large
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Tokens.spacing.extraSmall / 2

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                if (SystemUpdates.checking)
                                    return Tr.tr("Checking for updates…");
                                if (SystemUpdates.totalCount === 0)
                                    return Tr.tr("System is up to date");
                                return Tr.tr("%1 pending updates").arg(SystemUpdates.totalCount);
                            }
                            font: Tokens.font.title.medium
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: Tr.tr("%1 repo · %2 AUR · %3 Flatpak").arg(SystemUpdates.repoUpdates.length).arg(SystemUpdates.aurUpdates.length).arg(SystemUpdates.flatpakUpdates.length)
                            color: Colours.palette.onSurfaceVariant
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.formattedLastChecked()
                            color: Colours.palette.outline
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: SystemUpdates.error.length > 0
                    text: SystemUpdates.error
                    color: Colours.palette.error
                    font: Tokens.font.body.small
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    IconTextButton {
                        icon: "refresh"
                        text: SystemUpdates.checking ? Tr.tr("Checking…") : Tr.tr("Check now")
                        type: TextButton.Tonal
                        disabled: SystemUpdates.checking
                        onClicked: SystemUpdates.check(true)
                    }

                    IconTextButton {
                        icon: "system_update_alt"
                        text: SystemUpdates.updating ? Tr.tr("Updating…") : Tr.tr("Update system")
                        type: TextButton.Filled
                        disabled: SystemUpdates.updating || SystemUpdates.checking || SystemUpdates.totalCount === 0
                        onClicked: SystemUpdates.runSystemUpdate()
                    }
                }
            }
        }

        // Search filter
        StyledTextField {
            id: searchField

            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            visible: SystemUpdates.totalCount > 0
            placeholderText: Tr.tr("Filter packages...")
            leadingIcon: "search"
        }

        // Official Repositories
        SectionHeader {
            visible: root.filteredRepo.length > 0
            text: Tr.tr("Official Repositories (%1)").arg(root.filteredRepo.length)
        }

        Repeater {
            model: root.filteredRepo

            delegate: InfoRow {
                required property int index
                required property var modelData

                first: index === 0
                last: index === root.filteredRepo.length - 1
                icon: "inventory_2"
                label: modelData.name
                subtext: Tr.tr("Official repository")
                value: modelData.oldVersion ? `${modelData.oldVersion} → ${modelData.newVersion}` : modelData.newVersion
            }
        }

        // AUR
        SectionHeader {
            visible: root.filteredAur.length > 0
            text: Tr.tr("AUR (%1)").arg(root.filteredAur.length)
        }

        Repeater {
            model: root.filteredAur

            delegate: InfoRow {
                required property int index
                required property var modelData

                first: index === 0
                last: index === root.filteredAur.length - 1
                icon: "build"
                label: modelData.name
                subtext: Tr.tr("AUR")
                value: modelData.oldVersion ? `${modelData.oldVersion} → ${modelData.newVersion}` : modelData.newVersion
            }
        }

        // Flatpak
        SectionHeader {
            visible: root.filteredFlatpak.length > 0
            text: Tr.tr("Flatpak (%1)").arg(root.filteredFlatpak.length)
        }

        Repeater {
            model: root.filteredFlatpak

            delegate: InfoRow {
                required property int index
                required property var modelData

                first: index === 0
                last: index === root.filteredFlatpak.length - 1
                icon: "apps"
                label: modelData.name
                subtext: modelData.id || Tr.tr("Flatpak")
                value: modelData.newVersion || Tr.tr("Update available")
            }
        }

        // Empty filter state
        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.medium
            visible: SystemUpdates.totalCount > 0 && root.filteredRepo.length === 0 && root.filteredAur.length === 0 && root.filteredFlatpak.length === 0
            text: Tr.tr("No packages match \"%1\".").arg(searchField.text.trim())
            color: Colours.palette.outline
            font: Tokens.font.body.medium
            horizontalAlignment: Text.AlignHCenter
        }
    }
}
