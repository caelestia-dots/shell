import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import qs.components
import qs.components.controls
import qs.services

// A native top drawer: its background belongs to the frame's BlobGroup.
Item {
    id: root

    required property var screen
    required property var screenState
    readonly property var store: Todo
    readonly property bool presented: screen !== null && Todo.activeScreen === screen
    property real offsetScale: presented ? 0 : 1
    readonly property var columnNames: [Tr.tr("Backlog"), Tr.tr("On hold"), Tr.tr("In Progress"), Tr.tr("Done")]
    readonly property var columnIcons: ["inbox", "pause_circle", "pending", "task_alt"]
    property string selectedId: ""
    property int activeColumn: 0
    property int cursorRow: 0
    property bool editing: false
    property string editingId: ""
    property string recentlyMovedId: ""

    function showBoard() {
        Todo.openOn(screen);
    }

    function hideBoard() {
        if (presented)
            Todo.close();
    }

    function tasksForColumn(column) {
        const data = store.tasks || [];
        return data.filter(function (task) {
            return task.column === column;
        });
    }

    // Navigation is a two-dimensional cursor: preserve the row when moving
    // across columns and keep both the selected card and column in view.
    function selectColumn(column, preferredRow) {
        const target = Math.max(0, Math.min(3, column));
        const row = preferredRow === undefined ? cursorRow : preferredRow;
        const items = tasksForColumn(target);
        activeColumn = target;
        if (items.length) {
            cursorRow = Math.max(0, Math.min(items.length - 1, row));
            selectedId = items[cursorRow].id;
        } else {
            // An empty column is still selectable; retain the desired row.
            cursorRow = Math.max(0, row);
            selectedId = "";
        }
        Qt.callLater(function () {
            root.ensureSelectedVisible();
        });
    }

    function selectRelative(direction) {
        const items = tasksForColumn(activeColumn);
        if (!items.length) {
            selectedId = "";
            return;
        }
        const index = items.findIndex(function (t) {
            return t.id === selectedId;
        });
        const next = index < 0 ? (direction > 0 ? 0 : items.length - 1) : Math.max(0, Math.min(items.length - 1, index + direction));
        cursorRow = next;
        selectedId = items[next].id;
        Qt.callLater(function () {
            root.ensureSelectedVisible();
        });
    }

    function selectedTask() {
        return (store.tasks || []).find(function (t) {
            return t.id === selectedId;
        }) || null;
    }

    function restoreSelection() {
        const task = selectedTask();
        if (task) {
            const list = tasksForColumn(task.column);
            activeColumn = task.column;
            cursorRow = Math.max(0, list.findIndex(function (t) {
                return t.id === task.id;
            }));
        } else {
            selectColumn(activeColumn, 0);
        }
        Qt.callLater(function () {
            root.ensureSelectedVisible();
        });
    }

    function ensureSelectedVisible() {
        if (!root.visible)
            return;

        const column = columnRepeater.itemAt(activeColumn);
        if (!column)
            return;

        const margin = 14;
        const left = column.x;
        const right = column.x + column.width;
        const visibleLeft = horizontal.contentX;
        const visibleRight = horizontal.contentX + horizontal.width;
        if (left < visibleLeft + margin)
            horizontal.contentX = Math.max(0, left - margin);
        else if (right > visibleRight - margin)
            horizontal.contentX = Math.min(horizontal.contentWidth - horizontal.width, right - horizontal.width + margin);
        const items = tasksForColumn(activeColumn);
        const index = items.findIndex(function (t) {
            return t.id === selectedId;
        });
        if (index >= 0)
            column.ensureRowVisible(index);
    }

    function openEditor(task) {
        editingId = task ? task.id : "";
        titleField.text = task ? task.title : "";
        detailsField.text = task ? (task.details || "") : "";
        editing = true;
        // A deferred focus request must never resurrect focus in a cancelled modal.
        Qt.callLater(function () {
            if (root.visible && root.editing)
                titleField.forceActiveFocus();
        });
    }

    function closeEditor() {
        if (!editing)
            return;

        // Transfer focus while the form is still alive, before hiding/disable it.
        keyArea.forceActiveFocus();
        editing = false;
        editingId = "";
        // A second pass handles Controls focus transitions scheduled by Qt.
        Qt.callLater(function () {
            if (root.visible && !root.editing)
                keyArea.forceActiveFocus();
        });
    }

    function saveEditor() {
        const title = titleField.text.trim();
        if (!title) {
            titleField.forceActiveFocus();
            return;
        }
        const list = (store.tasks || []).slice();
        let savedId = editingId;
        if (editingId) {
            const idx = list.findIndex(function (t) {
                return t.id === editingId;
            });
            if (idx < 0)
                return;

            list[idx] = Object.assign({}, list[idx], {
                "title": title,
                "details": detailsField.text.trim()
            });
            activeColumn = list[idx].column;
        } else {
            savedId = Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 9);
            list.push({
                "id": savedId,
                "column": activeColumn,
                "title": title,
                "details": detailsField.text.trim(),
                "createdAt": new Date().toISOString()
            });
        }
        store.tasks = list;
        cursorRow = tasksForColumn(activeColumn).findIndex(function (t) {
            return t.id === savedId;
        });
        selectedId = savedId;
        closeEditor();
        Qt.callLater(function () {
            root.ensureSelectedVisible();
        });
    }

    function moveSelected(column) {
        const task = selectedTask();
        if (!task || column < 0 || column > 3)
            return;

        if (task.column === column)
            return;

        if (task.column !== column)
            store.tasks = store.tasks.map(function (t) {
                return t.id === task.id ? Object.assign({}, t, {
                    "column": column
                }) : t;
            });

        activeColumn = column;
        cursorRow = tasksForColumn(column).findIndex(function (t) {
            return t.id === task.id;
        });
        selectedId = task.id;
        recentlyMovedId = task.id;
        moveFlashTimer.restart();
        Qt.callLater(function () {
            root.ensureSelectedVisible();
        });
    }

    function moveSelectedHorizontally(direction) {
        const task = selectedTask();
        if (!task)
            return;

        // The selected task is authoritative, even if the active column
        // has not yet updated after a keyboard or mouse interaction.
        moveSelected(task.column + direction);
    }

    function reorderSelected(direction) {
        const task = selectedTask();
        if (!task)
            return;

        const columnTasks = tasksForColumn(task.column);
        const row = columnTasks.findIndex(function (t) {
            return t.id === task.id;
        });
        const targetRow = row + direction;
        if (row < 0 || targetRow < 0 || targetRow >= columnTasks.length)
            return;

        // The JSON array defines the visible order within each column.
        // Swap only these two tasks, leaving all other task data untouched.
        const list = (store.tasks || []).slice();
        const sourceIndex = list.findIndex(function (t) {
            return t.id === task.id;
        });
        const destinationId = columnTasks[targetRow].id;
        const destinationIndex = list.findIndex(function (t) {
            return t.id === destinationId;
        });
        if (sourceIndex < 0 || destinationIndex < 0)
            return;

        const other = list[destinationIndex];
        list[destinationIndex] = list[sourceIndex];
        list[sourceIndex] = other;
        store.tasks = list;
        activeColumn = task.column;
        cursorRow = targetRow;
        selectedId = task.id;
        recentlyMovedId = task.id;
        moveFlashTimer.restart();
        Qt.callLater(function () {
            root.ensureSelectedVisible();
        });
    }

    function deleteSelected() {
        const task = selectedTask();
        if (!task)
            return;

        const index = tasksForColumn(activeColumn).findIndex(function (t) {
            return t.id === task.id;
        });
        store.tasks = store.tasks.filter(function (t) {
            return t.id !== task.id;
        });
        selectColumn(activeColumn, Math.max(0, index));
    }

    // Qt Wayland exposes XKB keycodes (+8 from Linux evdev) here.
    // Commands follow the physical Q/E/D/H/J/K/L positions in any layout.
    function shortcutKey(event) {
        const physicalKeys = {
            "24": Qt.Key_Q,
            "26": Qt.Key_E,
            "40": Qt.Key_D,
            "43": Qt.Key_H,
            "44": Qt.Key_J,
            "45": Qt.Key_K,
            "46": Qt.Key_L
        };
        return physicalKeys[event.nativeScanCode] ?? event.key;
    }

    // In QKeyEvent with Shift held, the key is sometimes a symbol (!, @ ...)
    // instead of Qt.Key_1..4. Physical scancodes cover other keyboard layouts.
    function shortcutColumn(event) {
        if (event.key >= Qt.Key_1 && event.key <= Qt.Key_4)
            return event.key - Qt.Key_1;

        const bySymbol = {
            "!": 0,
            "@": 1,
            "#": 2,
            "$": 3,
            "\"": 1,
            "№": 2,
            ";": 3
        };
        if (Object.prototype.hasOwnProperty.call(bySymbol, event.text))
            return bySymbol[event.text];

        // XKB keycodes 10..13 are the main-row digits; evdev 2..5
        // are used by some environments. Never map numpad as main-row.
        const code = event.nativeScanCode;
        if (code >= 10 && code <= 13)
            return code - 10;

        if (code >= 2 && code <= 5)
            return code - 2;

        return -1;
    }

    visible: offsetScale < 1
    enabled: presented
    implicitWidth: Math.max(0, Math.min(parent.width - Tokens.padding.large * 2, 1120))
    implicitHeight: Math.max(0, Math.min(parent.height * 0.7, 520))
    anchors.topMargin: (-implicitHeight - 5) * offsetScale
    opacity: 1 - offsetScale
    onPresentedChanged: {
        if (presented)
            Qt.callLater(function () {
                root.restoreSelection();
                if (root.presented)
                    keyArea.forceActiveFocus();
            });
        else if (editing)
            closeEditor();
    }
    onActiveColumnChanged: Qt.callLater(function () {
        root.ensureSelectedVisible();
    })
    onSelectedIdChanged: Qt.callLater(function () {
        root.ensureSelectedVisible();
    })

    Connections {
        function onDashboardChanged() {
            if (root.screenState.dashboard)
                root.hideBoard();
        }

        function onLauncherChanged() {
            if (root.screenState.launcher)
                root.hideBoard();
        }

        function onSessionChanged() {
            if (root.screenState.session)
                root.hideBoard();
        }

        target: root.screenState
    }

    Timer {
        id: moveFlashTimer

        interval: 480
        repeat: false
        onTriggered: root.recentlyMovedId = ""
    }

    FocusScope {
        id: keyArea

        anchors.fill: parent
        focus: true
        Keys.onPressed: function (event) {
            if (root.editing) {
                if (event.key === Qt.Key_Escape) {
                    root.closeEditor();
                    event.accepted = true;
                }
                return;
            }
            const key = root.shortcutKey(event);
            const isUp = key === Qt.Key_Up || key === Qt.Key_K;
            const isDown = key === Qt.Key_Down || key === Qt.Key_J;
            const isLeft = key === Qt.Key_Left || key === Qt.Key_H;
            const isRight = key === Qt.Key_Right || key === Qt.Key_L;
            const isNav = isUp || isDown || isLeft || isRight;
            if (event.isAutoRepeat && !isNav) {
                event.accepted = true;
                return;
            }
            // Shift+1..4 moves immediately, including shifted layouts where
            // the digit produces a punctuation glyph.
            const shiftOnly = event.modifiers === Qt.ShiftModifier;
            const plain = event.modifiers === Qt.NoModifier;
            const col = (shiftOnly || plain) ? root.shortcutColumn(event) : -1;
            if (key === Qt.Key_Escape) {
                root.hideBoard();
            } else if (plain && key === Qt.Key_Q) {
                root.openEditor(null);
            } else if (plain && key === Qt.Key_E) {
                const task = root.selectedTask();
                if (task)
                    root.openEditor(task);
            } else if (shiftOnly && key === Qt.Key_D)
                root.deleteSelected();
            else if (shiftOnly && key === Qt.Key_Up)
                root.reorderSelected(-1);
            else if (shiftOnly && key === Qt.Key_Down)
                root.reorderSelected(1);
            else if (shiftOnly && key === Qt.Key_Left)
                root.moveSelectedHorizontally(-1);
            else if (shiftOnly && key === Qt.Key_Right)
                root.moveSelectedHorizontally(1);
            else if (shiftOnly && col >= 0)
                root.moveSelected(col);
            else if (plain && col >= 0)
                root.selectColumn(col);
            else if (plain && isUp)
                root.selectRelative(-1);
            else if (plain && isDown)
                root.selectRelative(1);
            else if (plain && isLeft)
                root.selectColumn(root.activeColumn - 1);
            else if (plain && isRight)
                root.selectColumn(root.activeColumn + 1);
            else
                return;
            event.accepted = true;
        }

        Item {
            id: board

            anchors.fill: parent

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    MaterialIcon {
                        text: "view_kanban"
                        fontStyle: Tokens.font.icon.large
                        color: Colours.palette.primary
                    }

                    StyledText {
                        text: Tr.tr("Tasks")
                        font: Tokens.font.title.large
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    IconTextButton {
                        icon: "add"
                        text: Tr.tr("New task")
                        font: Tokens.font.body.medium
                        type: ButtonBase.Tonal
                        onClicked: root.openEditor(null)
                    }

                    IconButton {
                        icon: "close"
                        type: ButtonBase.Text
                        onClicked: root.hideBoard()
                    }
                }

                StyledRect {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: Colours.palette.outlineVariant
                }

                Flickable {
                    id: horizontal

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: Math.max(width, 960)
                    contentHeight: height
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds

                    Row {
                        width: horizontal.contentWidth
                        height: horizontal.height
                        spacing: Tokens.spacing.medium

                        Repeater {
                            id: columnRepeater

                            model: 4

                            delegate: Rectangle {
                                id: columnCard

                                required property int index
                                readonly property int columnIndex: index

                                function ensureRowVisible(row) {
                                    if (row >= 0 && row < taskViewport.count)
                                        taskViewport.positionViewAtIndex(row, ListView.Contain);
                                }

                                width: (horizontal.contentWidth - Tokens.spacing.medium * 3) / 4
                                height: horizontal.height
                                radius: Tokens.rounding.extraLarge
                                color: Colours.tPalette.surfaceContainer

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: Tokens.padding.medium
                                    spacing: Tokens.spacing.medium

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Tokens.spacing.small

                                        MaterialIcon {
                                            text: root.columnIcons[columnCard.columnIndex]
                                            fontStyle: Tokens.font.icon.small
                                            color: root.activeColumn === columnCard.columnIndex ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                                        }

                                        StyledText {
                                            text: root.columnNames[columnCard.columnIndex]
                                            color: root.activeColumn === columnCard.columnIndex ? Colours.palette.primary : Colours.palette.onSurfaceVariant
                                            font: Tokens.font.body.medium
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                        }

                                        StyledText {
                                            text: String(root.tasksForColumn(columnCard.columnIndex).length)
                                            color: Colours.palette.onSurfaceVariant
                                            font: Tokens.font.body.small
                                        }
                                    }

                                    StyledRect {
                                        Layout.alignment: Qt.AlignHCenter
                                        implicitWidth: parent.width * 0.45
                                        implicitHeight: 3
                                        radius: Tokens.rounding.full
                                        color: root.activeColumn === columnCard.columnIndex ? Colours.palette.primary : "transparent"
                                    }

                                    ListView {
                                        id: taskViewport

                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        clip: true
                                        spacing: Tokens.spacing.small
                                        boundsBehavior: Flickable.StopAtBounds
                                        model: root.tasksForColumn(columnCard.columnIndex)

                                        delegate: Rectangle {
                                            id: taskCard

                                            required property var modelData

                                            width: taskViewport.width
                                            implicitHeight: taskContents.implicitHeight + Tokens.padding.medium * 2
                                            radius: Tokens.rounding.medium
                                            color: modelData.id === root.recentlyMovedId ? Colours.palette.secondaryContainer : modelData.id === root.selectedId ? Colours.palette.primaryContainer : taskMouse.containsMouse ? Colours.palette.surfaceContainerHighest : Colours.palette.surfaceContainerHigh

                                            Column {
                                                id: taskContents

                                                x: Tokens.padding.medium
                                                y: Tokens.padding.medium
                                                width: taskCard.width - Tokens.padding.medium * 2
                                                spacing: Tokens.spacing.small

                                                StyledText {
                                                    width: parent.width
                                                    text: taskCard.modelData.title
                                                    color: taskCard.modelData.id === root.selectedId ? Colours.palette.onPrimaryContainer : Colours.palette.onSurface
                                                    font: Tokens.font.body.medium
                                                    wrapMode: Text.Wrap
                                                }

                                                StyledText {
                                                    width: parent.width
                                                    visible: !!taskCard.modelData.details
                                                    text: taskCard.modelData.details || ""
                                                    color: taskCard.modelData.id === root.selectedId ? Colours.palette.onPrimaryContainer : Colours.palette.onSurfaceVariant
                                                    font: Tokens.font.body.small
                                                    wrapMode: Text.Wrap
                                                    maximumLineCount: 3
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            MouseArea {
                                                id: taskMouse

                                                anchors.fill: parent
                                                hoverEnabled: true
                                                onClicked: {
                                                    root.selectedId = taskCard.modelData.id;
                                                    root.activeColumn = columnCard.columnIndex;
                                                    root.cursorRow = root.tasksForColumn(columnCard.columnIndex).findIndex(function (t) {
                                                        return t.id === taskCard.modelData.id;
                                                    });
                                                    keyArea.forceActiveFocus();
                                                    Qt.callLater(function () {
                                                        root.ensureSelectedVisible();
                                                    });
                                                }
                                                onDoubleClicked: {
                                                    root.selectedId = taskCard.modelData.id;
                                                    root.activeColumn = columnCard.columnIndex;
                                                    root.openEditor(taskCard.modelData);
                                                }
                                            }

                                            Behavior on color {
                                                ColorAnimation {
                                                    duration: 155
                                                }
                                            }
                                        }
                                    }

                                    IconTextButton {
                                        Layout.fillWidth: true
                                        icon: "add"
                                        text: Tr.tr("Add task")
                                        type: ButtonBase.Text
                                        font: Tokens.font.body.small
                                        onClicked: {
                                            root.activeColumn = columnCard.columnIndex;
                                            root.openEditor(null);
                                        }
                                    }
                                }

                                Behavior on color {
                                    ColorAnimation {
                                        duration: 160
                                    }
                                }
                            }
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Q create  ·  E edit  ·  Shift+←→ move  ·  Shift+↑↓ reorder  ·  Shift+1–4 column  ·  Shift+D delete")
                    font: Tokens.font.body.small
                    color: Colours.palette.onSurfaceVariant
                    elide: Text.ElideRight
                }
            }
        }

        // Inline modal editor: Q to create, E or double click to edit.
        Rectangle {
            id: editorShade

            anchors.fill: parent
            // Remain painted for the fade-out, but never intercept input when closed.
            visible: true
            enabled: root.editing
            opacity: root.editing ? 1 : 0
            color: Qt.alpha("black", 0.65)
            z: 5

            MouseArea {
                anchors.fill: parent
                onClicked: root.closeEditor()
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, 520)
                height: Math.min(parent.height - Tokens.padding.large * 2, 380)
                scale: root.editing ? 1 : 0.96
                radius: Tokens.rounding.extraLarge
                color: Colours.palette.surfaceContainerHigh
                border.color: Colours.palette.outline

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large
                    spacing: Tokens.spacing.medium

                    StyledText {
                        text: root.editingId ? Tr.tr("Edit task") : Tr.tr("New task · %1").arg(root.columnNames[root.activeColumn])
                        color: Colours.palette.onSurface
                        font: Tokens.font.title.medium
                    }

                    StyledTextField {
                        id: titleField

                        Layout.fillWidth: true
                        placeholderText: Tr.tr("Task title")
                        color: Colours.palette.onSurface
                        font: Tokens.font.body.medium
                        selectByMouse: true
                        // Consume Escape before TextField's own key handling.
                        Keys.priority: Keys.BeforeItem
                        Keys.onPressed: function (event) {
                            if (event.key === Qt.Key_Escape) {
                                root.closeEditor();
                                event.accepted = true;
                            }
                        }
                        onAccepted: root.saveEditor()
                    }

                    TextArea {
                        id: detailsField

                        // Width is supplied by the layout; keep wrapped text
                        // out of the editor's implicit width calculation.
                        implicitWidth: 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        placeholderText: Tr.tr("Description (optional)")
                        wrapMode: TextEdit.Wrap
                        color: Colours.palette.onSurface
                        font: Tokens.font.body.medium
                        Keys.priority: Keys.BeforeItem
                        Keys.onPressed: function (event) {
                            if (event.key === Qt.Key_Escape) {
                                root.closeEditor();
                                event.accepted = true;
                            } else if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                                root.saveEditor();
                                event.accepted = true;
                            }
                        }

                        background: Rectangle {
                            radius: Tokens.rounding.small
                            color: Colours.palette.surfaceContainerLow
                            border.color: Colours.palette.outlineVariant
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        spacing: Tokens.spacing.small

                        TextButton {
                            type: ButtonBase.Text
                            text: Tr.tr("Cancel")
                            onClicked: root.closeEditor()
                        }

                        TextButton {
                            text: Tr.tr("Save")
                            onClicked: root.saveEditor()
                        }
                    }
                }

                Behavior on scale {
                    NumberAnimation {
                        duration: 190
                        easing.type: Easing.OutCubic
                    }
                }
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: 170
                    easing.type: Easing.OutCubic
                }
            }
        }
    }

    Behavior on offsetScale {
        Anim {}
    }
}
