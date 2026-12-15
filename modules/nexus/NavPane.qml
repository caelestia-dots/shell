import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus
import qs.modules.nexus.navpane

ColumnLayout {
    id: root

    required property NexusState nState

    function focusSearch(): void {
        searchField.forceActiveFocus(Qt.ShortcutFocusReason);
        searchField.selectAll();
    }

    function clearSearch(): bool {
        if (!searchField.text.length || searchField.inputMethodComposing)
            return false;
        searchField.clear();
        searchField.forceActiveFocus();
        return true;
    }

    spacing: Tokens.spacing.large

    Shortcut {
        sequence: "Ctrl+F"
        context: Qt.WindowShortcut
        enabled: root.visible && !root.nState.animatingContainer
        autoRepeat: false
        onActivated: root.focusSearch()
    }

    SearchBar {
        id: searchField

        // The results are pulled up under the field by a negative margin, so it has to stay on top for clicks
        z: 1

        Layout.fillWidth: true

        placeholderText: Tr.tr("Search settings")
        font: Tokens.font.body.large

        bg.color: Colours.tPalette.m3surfaceContainerLowest
        bg.border.color: Colours.palette.m3outlineVariant
        searchIcon.fontStyle: Tokens.font.icon.medium
        searchIcon.anchors.leftMargin: Tokens.padding.largeIncreased
        clearIcon.font: Tokens.font.icon.medium
        clearIcon.padding: Tokens.padding.extraSmall

        onAccepted: locations.openSelection()

        Keys.onUpPressed: locations.moveSelection(-1)
        Keys.onDownPressed: locations.moveSelection(1)
        Keys.onEscapePressed: event => {
            // A held Escape must not clear the query and immediately close Nexus.
            event.accepted = event.isAutoRepeat || root.clearSearch();
        }
        Keys.onPressed: event => {
            if (!(event.modifiers & Qt.ControlModifier) || !root.nState.searchOpen || inputMethodComposing)
                return;

            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & (Qt.ShiftModifier | Qt.AltModifier | Qt.MetaModifier))) {
                // Consume even for a non-toggle result, so Ctrl+Enter never opens it.
                event.accepted = true;
                if (!event.isAutoRepeat)
                    locations.toggleSelection();
            } else if (event.key === Qt.Key_J) {
                locations.moveSelection(1);
                event.accepted = true;
            } else if (event.key === Qt.Key_K) {
                locations.moveSelection(-1);
                event.accepted = true;
            }
        }

        Behavior on bg.border.color {
            CAnim {}
        }

        Binding {
            target: root.nState
            property: "searchOpen"
            value: searchField.text.length > 0
        }

        Binding {
            target: root.nState
            property: "searchText"
            value: searchField.text
        }
    }

    NavLocations {
        id: locations

        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.topMargin: -topMargin
        Layout.bottomMargin: -bottomMargin
        nState: root.nState
        keyboardActive: searchField.activeFocus
    }

    Item {
        id: footer

        Layout.fillWidth: true
        implicitHeight: hints.implicitHeight
        visible: locations.resultCount > 0
        z: 1

        Flow {
            id: hints

            readonly property real singleLineWidth: {
                const items = [resultCount, navigateHint, openHint, toggleHint].filter(item => item.visible);
                return items.reduce((total, item) => total + item.naturalWidth, 0) + Math.max(0, items.length - 1) * spacing;
            }

            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(0, Math.min(footer.width, singleLineWidth))
            spacing: Tokens.spacing.small

            StyledText {
                id: resultCount

                readonly property real naturalWidth: implicitWidth

                width: Math.min(footer.width, naturalWidth)
                height: Math.max(implicitHeight, navigateHint.implicitHeight)
                text: Tr.trN("%n result", "%n results", locations.resultCount)
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }

            KeyHint {
                id: navigateHint

                visible: searchField.activeFocus
                availableWidth: footer.width
                keyText: "↑↓"
                label: Tr.tr("Navigate")
            }

            KeyHint {
                id: openHint

                visible: searchField.activeFocus
                availableWidth: footer.width
                keyText: "↵"
                label: Tr.tr("Open")
            }

            KeyHint {
                id: toggleHint

                visible: searchField.activeFocus && locations.canToggleSelection
                availableWidth: footer.width
                keyText: "Ctrl ↵"
                label: Tr.tr("Toggle")
            }
        }
    }

    component KeyHint: Item {
        id: hint

        required property real availableWidth
        required property string keyText
        required property string label
        readonly property real spacing: Tokens.spacing.extraSmall
        readonly property real naturalWidth: keycap.implicitWidth + spacing + hintLabel.implicitWidth

        implicitWidth: Math.max(0, Math.min(availableWidth, naturalWidth))
        implicitHeight: Math.max(keycap.height, hintLabel.implicitHeight)

        Rectangle {
            id: keycap

            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: keyLabel.implicitWidth + Tokens.padding.extraSmall * 2
            width: Math.min(hint.width, implicitWidth)
            height: keyLabel.implicitHeight + Tokens.padding.extraSmall
            radius: Tokens.rounding.extraSmall
            color: Colours.tPalette.m3surfaceContainerHigh

            StyledText {
                id: keyLabel

                anchors.centerIn: parent
                width: Math.min(implicitWidth, keycap.width)
                text: hint.keyText
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }
        }

        StyledText {
            id: hintLabel

            anchors.left: keycap.right
            anchors.leftMargin: hint.spacing
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, hint.width - keycap.width - hint.spacing)
            text: hint.label
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.small
            elide: Text.ElideRight
        }
    }
}
