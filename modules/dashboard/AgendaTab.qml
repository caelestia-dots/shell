pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.Services
import qs.components
import qs.components.containers
import qs.components.controls
import qs.modules.nexus

Item {
    id: root

    required property ScreenState screenState

    property var detailEvent: null
    property var detailTask: null

    readonly property bool showCalendarPane: Config.dashboard.agenda.showCalendar
    readonly property bool showTasksPane: Config.dashboard.agenda.showTasks
    readonly property bool anyPane: showCalendarPane || showTasksPane

    function todayString(): string {
        const today = new Date();
        return `${today.getFullYear()}-${String(today.getMonth() + 1).padStart(2, "0")}-${String(today.getDate()).padStart(2, "0")}`;
    }

    function formatDay(value: string): string {
        if (!value)
            return "";
        const date = new Date(`${value}T00:00:00`);
        if (isNaN(date.getTime()))
            return value;
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        const diff = Math.round((date - today) / 86400000);
        if (diff === 0)
            return Tr.tr("Today");
        if (diff === 1)
            return Tr.tr("Tomorrow");
        if (diff === -1)
            return Tr.tr("Yesterday");
        return Tr.formatDateTime(date, "ddd, MMM d");
    }

    function rangeSubtitle(): string {
        const calDays = GlobalConfig.dashboard.agenda.calendarDays;
        const taskDays = GlobalConfig.dashboard.agenda.taskDays;
        if (root.showCalendarPane && root.showTasksPane)
            return Tr.tr("Next %1 days · tasks due within %2 days").arg(calDays).arg(taskDays);
        if (root.showCalendarPane)
            return Tr.tr("Next %1 days").arg(calDays);
        if (root.showTasksPane)
            return Tr.tr("Tasks due within %1 days").arg(taskDays);
        return "";
    }

    function formatEventWhen(event: var): string {
        if (!event)
            return "";
        const day = root.formatDay(event.date);
        if (event.allDay) {
            if (event.endDate && event.endDate.length > 0 && event.endDate !== event.date)
                return `${day} – ${root.formatDay(event.endDate)} · ${Tr.tr("All day")}`;
            return `${day} · ${Tr.tr("All day")}`;
        }
        let value = `${day} · ${event.time}`;
        if (event.endTime && event.endTime.length > 0 && event.endTime !== event.time)
            value += ` – ${event.endTime}`;
        return value;
    }

    function taskDueLabel(task: var): string {
        if (!task)
            return "";
        if (task.overdue)
            return Tr.tr("Overdue");
        if (!task.date || task.date.length === 0)
            return Tr.tr("No due date");
        if (task.date === root.todayString())
            return task.time && task.time.length > 0 ? task.time : Tr.tr("Today");
        const day = root.formatDay(task.date);
        return task.time && task.time.length > 0 ? `${day} · ${task.time}` : day;
    }

    function sourceColour(colorValue: string, sourceId: string): color {
        const trimmed = (colorValue || "").trim();
        if (/^#[0-9a-fA-F]{6}$/.test(trimmed))
            return trimmed;
        const palette = [Colours.palette.primary, Colours.palette.secondary, Colours.palette.tertiary];
        let hash = 0;
        const key = sourceId || "";
        for (let i = 0; i < key.length; ++i)
            hash = (hash * 31 + key.charCodeAt(i)) >>> 0;
        return palette[hash % palette.length];
    }

    function priorityColour(priority: int): color {
        switch (priority) {
        case 4:
            return Colours.palette.error;
        case 3:
            return Colours.palette.tertiary;
        case 2:
            return Colours.palette.primary;
        default:
            return Colours.palette.outline;
        }
    }

    function dueColour(task: var): color {
        if (task.overdue)
            return Colours.palette.error;
        if (task.date === root.todayString())
            return Colours.palette.primary;
        return Colours.palette.onSurfaceVariant;
    }

    function sectionLabel(key: string, date: string): string {
        if (key === "day")
            return root.formatDay(date);
        if (key === "overdue")
            return Tr.tr("Overdue");
        if (key === "today")
            return Tr.tr("Today");
        return Tr.tr("Upcoming");
    }

    function isSafeUrl(value: string): bool {
        return /^https?:\/\//i.test((value || "").trim());
    }

    function openUrl(value: string): void {
        if (!root.isSafeUrl(value))
            return;
        Qt.openUrlExternally(value.trim());
    }

    function openNexus(): void {
        WindowFactory.create();
    }

    function detailEventValue(key: string, fallback: var): var {
        if (!root.detailEvent)
            return fallback;
        const value = root.detailEvent[key];
        return value === undefined || value === null ? fallback : value;
    }

    function detailTaskValue(key: string, fallback: var): var {
        if (!root.detailTask)
            return fallback;
        const value = root.detailTask[key];
        return value === undefined || value === null ? fallback : value;
    }

    function detailSourceLabel(): string {
        if (root.detailEvent)
            return root.detailEvent.calendar || Tr.tr("Calendar");
        if (root.detailTask) {
            const project = root.detailTask.project || "";
            if (project.length > 0)
                return project;
            const sourceName = root.detailTask.sourceName || "";
            if (sourceName.length > 0)
                return sourceName;
        }
        return Tr.tr("Task");
    }

    function showEvent(event: var): void {
        root.detailTask = null;
        root.detailEvent = event;
    }

    function showTask(task: var): void {
        root.detailEvent = null;
        root.detailTask = task;
    }

    function closeDetail(): void {
        root.detailEvent = null;
        root.detailTask = null;
    }

    function applyPendingDate(): void {
        if (!root.screenState)
            return;
        const value = root.screenState.pendingAgendaDate;
        if (value && value.length > 0) {
            AgendaService.setSelectedDate(value);
            root.screenState.pendingAgendaDate = "";
        }
    }

    function submitQuickTask(): void {
        const content = quickAddField.text.trim();
        if (content.length === 0)
            return;
        const due = AgendaService.dayMode ? AgendaService.selectedDate : root.todayString();
        if (AgendaService.addLocalTask(content, due, "", 1))
            quickAddField.text = "";
    }

    implicitWidth: 854
    implicitHeight: 570

    Component.onCompleted: root.applyPendingDate()

    Connections {
        function onPendingAgendaDateChanged(): void {
            root.applyPendingDate();
        }

        target: root.screenState
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            IconButton {
                visible: AgendaService.dayMode
                icon: "chevron_left"
                type: IconButton.Text
                isRound: true
                onClicked: AgendaService.shiftSelectedDate(-1)
            }

            ColumnLayout {
                spacing: 0

                StyledText {
                    text: AgendaService.dayMode ? root.formatDay(AgendaService.selectedDate) : Tr.tr("Agenda")
                    font: Tokens.font.title.builders.large.weight(Font.DemiBold).build()
                    color: Colours.palette.onSurface
                }

                StyledText {
                    visible: text.length > 0
                    text: AgendaService.dayMode ? Tr.tr("Selected day") : root.rangeSubtitle()
                    color: Colours.palette.onSurfaceVariant
                    font: Tokens.font.label.small
                }
            }

            IconButton {
                visible: AgendaService.dayMode
                icon: "chevron_right"
                type: IconButton.Text
                isRound: true
                onClicked: AgendaService.shiftSelectedDate(1)
            }

            Item {
                Layout.fillWidth: true
            }

            IconTextButton {
                icon: "today"
                text: Tr.tr("Today")
                type: IconTextButton.Text
                onClicked: AgendaService.setSelectedDate(root.todayString())
            }

            IconTextButton {
                visible: AgendaService.dayMode
                icon: "date_range"
                text: Tr.tr("%1 days").arg(GlobalConfig.dashboard.agenda.calendarDays)
                type: IconTextButton.Text
                onClicked: AgendaService.clearSelectedDate()
            }

            IconButton {
                icon: "refresh"
                type: IconButton.Text
                isRound: true
                onClicked: AgendaService.refreshAll()
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            RowLayout {
                anchors.fill: parent
                spacing: Tokens.spacing.medium

                StyledRect {
                    id: calendarPane

                    visible: root.showCalendarPane
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1

                    color: Colours.tPalette.surfaceContainer
                    radius: Tokens.rounding.extraLarge

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Tokens.padding.large
                        spacing: Tokens.spacing.small

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                text: "calendar_month"
                                color: Colours.palette.primary
                                fontStyle: Tokens.font.icon.medium
                            }

                            StyledText {
                                text: Tr.tr("Calendar")
                                font: Tokens.font.title.small
                                color: Colours.palette.onSurface
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            StyledText {
                                visible: AgendaService.calendarStale
                                text: Tr.tr("Cached")
                                color: Colours.palette.tertiary
                                font: Tokens.font.label.small
                            }

                            StyledText {
                                text: AgendaService.calendarEvents.length
                                font: Tokens.font.label.small
                                color: Colours.palette.onSurfaceVariant
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: AgendaService.calendarError.length > 0
                            text: AgendaService.calendarError
                            color: Colours.palette.error
                            font: Tokens.font.label.small
                            wrapMode: Text.WordWrap
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: !AgendaService.hasCalendarSources
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "event_busy"
                                color: Colours.palette.outlineVariant
                                fontStyle: Tokens.font.icon.builders.extraLarge.scale(1.5).build()
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: Tr.tr("No calendars configured")
                                font: Tokens.font.title.small
                                color: Colours.palette.onSurface
                            }

                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: Tr.tr("Add an ICS feed, a local calendar folder or a CalDAV account in Nexus settings.")
                                color: Colours.palette.onSurfaceVariant
                                font: Tokens.font.body.small
                                wrapMode: Text.WordWrap
                            }

                            TextButton {
                                Layout.alignment: Qt.AlignHCenter
                                text: Tr.tr("Open settings")
                                type: TextButton.Tonal
                                onClicked: root.openNexus()
                            }
                        }

                        StyledFlickable {
                            id: calendarFlick

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: calendarColumn.implicitHeight
                            visible: AgendaService.hasCalendarSources && AgendaService.calendarEvents.length > 0

                            Column {
                                id: calendarColumn

                                width: calendarFlick.width
                                spacing: Tokens.spacing.small

                                Repeater {
                                    model: AgendaService.calendarSections

                                    delegate: Column {
                                        id: calendarSection

                                        required property var modelData

                                        width: calendarColumn.width
                                        spacing: Tokens.spacing.extraSmall

                                        StyledText {
                                            text: root.formatDay(calendarSection.modelData.date)
                                            topPadding: Tokens.padding.small
                                            font: Tokens.font.label.medium
                                            color: Colours.palette.primary
                                        }

                                        Repeater {
                                            model: calendarSection.modelData.events ?? []

                                            delegate: Item {
                                                id: eventItem

                                                required property var modelData

                                                width: calendarSection.width
                                                implicitHeight: eventRow.implicitHeight + Tokens.padding.small * 2

                                                StateLayer {
                                                    radius: Tokens.rounding.small
                                                    onClicked: root.showEvent(eventItem.modelData)
                                                }

                                                RowLayout {
                                                    id: eventRow

                                                    anchors.fill: parent
                                                    anchors.leftMargin: Tokens.padding.small
                                                    anchors.rightMargin: Tokens.padding.small
                                                    spacing: Tokens.spacing.small

                                                    StyledText {
                                                        Layout.preferredWidth: 56
                                                        Layout.alignment: Qt.AlignTop
                                                        text: eventItem.modelData.allDay ? Tr.tr("All day") : eventItem.modelData.time
                                                        color: Colours.palette.onSurfaceVariant
                                                        font: Tokens.font.label.small
                                                        elide: Text.ElideRight
                                                    }

                                                    Rectangle {
                                                        Layout.alignment: Qt.AlignTop
                                                        Layout.topMargin: Tokens.padding.extraSmall
                                                        implicitWidth: 8
                                                        implicitHeight: 8
                                                        radius: 4
                                                        color: root.sourceColour(eventItem.modelData.color, eventItem.modelData.sourceId)
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 0

                                                        StyledText {
                                                            Layout.fillWidth: true
                                                            text: eventItem.modelData.summary.length > 0 ? eventItem.modelData.summary : Tr.tr("Untitled event")
                                                            font: Tokens.font.body.medium
                                                            color: Colours.palette.onSurface
                                                            wrapMode: Text.WordWrap
                                                            maximumLineCount: 2
                                                            elide: Text.ElideRight
                                                        }

                                                        StyledText {
                                                            Layout.fillWidth: true
                                                            visible: text.length > 0
                                                            text: {
                                                                const parts = [];
                                                                if (eventItem.modelData.location)
                                                                    parts.push(eventItem.modelData.location);
                                                                if (eventItem.modelData.calendar)
                                                                    parts.push(eventItem.modelData.calendar);
                                                                return parts.join(" · ");
                                                            }
                                                            color: Colours.palette.onSurfaceVariant
                                                            font: Tokens.font.label.small
                                                            elide: Text.ElideRight
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: AgendaService.hasCalendarSources && AgendaService.calendarEvents.length === 0 && !AgendaService.loadingCalendar
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: AgendaService.calendarError.length > 0 ? "event_busy" : "event_available"
                                color: Colours.palette.outlineVariant
                                fontStyle: Tokens.font.icon.builders.extraLarge.scale(1.5).build()
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: AgendaService.calendarError.length > 0 ? Tr.tr("Calendar unavailable") : AgendaService.dayMode ? Tr.tr("No events on this day") : Tr.tr("No events in the next %1 days").arg(GlobalConfig.dashboard.agenda.calendarDays)
                                color: Colours.palette.onSurfaceVariant
                                font: Tokens.font.body.small
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: AgendaService.loadingCalendar && AgendaService.calendarEvents.length === 0 && AgendaService.hasCalendarSources
                            text: Tr.tr("Loading calendar...")
                            color: Colours.palette.onSurfaceVariant
                            font: Tokens.font.body.small
                        }
                    }
                }

                StyledRect {
                    id: tasksPane

                    visible: root.showTasksPane
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 1

                    color: Colours.tPalette.surfaceContainer
                    radius: Tokens.rounding.extraLarge

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Tokens.padding.large
                        spacing: Tokens.spacing.small

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                text: "checklist"
                                color: Colours.palette.secondary
                                fontStyle: Tokens.font.icon.medium
                            }

                            StyledText {
                                text: Tr.tr("Tasks")
                                font: Tokens.font.title.small
                                color: Colours.palette.onSurface
                            }

                            Item {
                                Layout.fillWidth: true
                            }

                            StyledText {
                                visible: AgendaService.tasksStale
                                text: Tr.tr("Cached")
                                color: Colours.palette.tertiary
                                font: Tokens.font.label.small
                            }

                            StyledText {
                                text: AgendaService.tasks.length
                                font: Tokens.font.label.small
                                color: Colours.palette.onSurfaceVariant
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: AgendaService.tasksError.length > 0
                            text: AgendaService.tasksError
                            color: Colours.palette.error
                            font: Tokens.font.label.small
                            wrapMode: Text.WordWrap
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: !AgendaService.hasTaskSources
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "task_alt"
                                color: Colours.palette.outlineVariant
                                fontStyle: Tokens.font.icon.builders.extraLarge.scale(1.5).build()
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: Tr.tr("No task sources configured")
                                font: Tokens.font.title.small
                                color: Colours.palette.onSurface
                            }

                            StyledText {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                text: Tr.tr("Add Todoist, CalDAV, Vikunja, TickTick or a local todo.txt list in Nexus settings.")
                                color: Colours.palette.onSurfaceVariant
                                font: Tokens.font.body.small
                                wrapMode: Text.WordWrap
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignHCenter
                                spacing: Tokens.spacing.small

                                TextButton {
                                    text: Tr.tr("Enable local todo.txt")
                                    type: TextButton.Tonal
                                    onClicked: AgendaService.ensureDefaultLocalTaskSource()
                                }

                                TextButton {
                                    text: Tr.tr("Open settings")
                                    type: TextButton.Text
                                    onClicked: root.openNexus()
                                }
                            }
                        }

                        StyledFlickable {
                            id: tasksFlick

                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            contentWidth: width
                            contentHeight: tasksColumn.implicitHeight
                            visible: AgendaService.hasTaskSources && AgendaService.tasks.length > 0

                            Column {
                                id: tasksColumn

                                width: tasksFlick.width
                                spacing: Tokens.spacing.small

                                Repeater {
                                    model: AgendaService.taskSections

                                    delegate: Column {
                                        id: taskSection

                                        required property var modelData

                                        width: tasksColumn.width
                                        spacing: Tokens.spacing.extraSmall

                                        StyledText {
                                            text: root.sectionLabel(taskSection.modelData.key, taskSection.modelData.date ?? "")
                                            topPadding: Tokens.padding.small
                                            font: Tokens.font.label.medium
                                            color: taskSection.modelData.key === "overdue" ? Colours.palette.error : Colours.palette.secondary
                                        }

                                        Repeater {
                                            model: taskSection.modelData.tasks ?? []

                                            delegate: Item {
                                                id: taskItem

                                                required property var modelData

                                                width: taskSection.width
                                                implicitHeight: taskRow.implicitHeight + Tokens.padding.small * 2

                                                StateLayer {
                                                    radius: Tokens.rounding.small
                                                    onClicked: root.showTask(taskItem.modelData)
                                                }

                                                RowLayout {
                                                    id: taskRow

                                                    anchors.fill: parent
                                                    anchors.leftMargin: Tokens.padding.small
                                                    anchors.rightMargin: Tokens.padding.small
                                                    spacing: Tokens.spacing.small

                                                    Item {
                                                        implicitWidth: 28
                                                        implicitHeight: 28
                                                        Layout.alignment: Qt.AlignTop

                                                        MaterialIcon {
                                                            anchors.centerIn: parent
                                                            text: taskItem.modelData.readOnly ? "lock" : "check_box_outline_blank"
                                                            color: taskItem.modelData.readOnly ? Colours.palette.outline : Colours.palette.primary
                                                            fontStyle: Tokens.font.icon.medium
                                                        }

                                                        StateLayer {
                                                            anchors.fill: parent
                                                            disabled: taskItem.modelData.readOnly
                                                            onClicked: AgendaService.completeTask(taskItem.modelData.sourceId, taskItem.modelData.id)
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 0

                                                        StyledText {
                                                            Layout.fillWidth: true
                                                            text: taskItem.modelData.content
                                                            font: Tokens.font.body.medium
                                                            color: Colours.palette.onSurface
                                                            wrapMode: Text.WordWrap
                                                            maximumLineCount: 2
                                                            elide: Text.ElideRight
                                                        }

                                                        RowLayout {
                                                            spacing: Tokens.spacing.small

                                                            StyledText {
                                                                visible: text.length > 0
                                                                text: taskItem.modelData.project ?? ""
                                                                color: Colours.palette.onSurfaceVariant
                                                                font: Tokens.font.label.small
                                                                elide: Text.ElideRight
                                                            }

                                                            StyledText {
                                                                visible: text.length > 0 && (taskItem.modelData.project ?? "").length > 0
                                                                text: "·"
                                                                color: Colours.palette.outline
                                                                font: Tokens.font.label.small
                                                            }

                                                            StyledText {
                                                                text: root.taskDueLabel(taskItem.modelData)
                                                                color: root.dueColour(taskItem.modelData)
                                                                font: Tokens.font.label.small
                                                            }

                                                            StyledText {
                                                                visible: (taskItem.modelData.sourceName ?? "").length > 0
                                                                text: taskItem.modelData.sourceName ?? ""
                                                                color: Colours.palette.outline
                                                                font: Tokens.font.label.small
                                                                elide: Text.ElideRight
                                                            }
                                                        }
                                                    }

                                                    Rectangle {
                                                        Layout.alignment: Qt.AlignVCenter
                                                        implicitWidth: 8
                                                        implicitHeight: 8
                                                        radius: 4
                                                        color: root.priorityColour(taskItem.modelData.priority)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: AgendaService.hasTaskSources && AgendaService.tasks.length === 0 && !AgendaService.loadingTasks
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                Layout.alignment: Qt.AlignHCenter
                                text: "task_alt"
                                color: Colours.palette.outlineVariant
                                fontStyle: Tokens.font.icon.builders.extraLarge.scale(1.5).build()
                            }

                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                text: AgendaService.dayMode ? Tr.tr("No tasks due on this day") : Tr.tr("No tasks due")
                                color: Colours.palette.onSurfaceVariant
                                font: Tokens.font.body.small
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: AgendaService.loadingTasks && AgendaService.tasks.length === 0 && AgendaService.hasTaskSources
                            text: Tr.tr("Loading tasks...")
                            color: Colours.palette.onSurfaceVariant
                            font: Tokens.font.body.small
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            visible: AgendaService.hasLocalTaskSource
                            spacing: Tokens.spacing.small

                            StyledTextField {
                                id: quickAddField

                                Layout.fillWidth: true
                                type: StyledTextField.Filled
                                placeholderText: Tr.tr("Add a task...")
                                leadingIcon: "add_task"
                                verticalPadding: Tokens.padding.small
                                onAccepted: root.submitQuickTask()
                            }

                            IconButton {
                                icon: "add"
                                type: IconButton.Tonal
                                isRound: true
                                disabled: quickAddField.text.trim().length === 0
                                onClicked: root.submitQuickTask()
                            }
                        }
                    }
                }

                Item {
                    visible: !root.anyPane
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            Layout.alignment: Qt.AlignHCenter
                            text: "event_busy"
                            color: Colours.palette.outlineVariant
                            fontStyle: Tokens.font.icon.builders.extraLarge.scale(1.5).build()
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Tr.tr("Agenda is off")
                            font: Tokens.font.title.medium
                            color: Colours.palette.onSurface
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            text: Tr.tr("Enable Calendar or Tasks in Nexus settings.")
                            font: Tokens.font.body.small
                            color: Colours.palette.onSurfaceVariant
                        }

                        TextButton {
                            Layout.alignment: Qt.AlignHCenter
                            text: Tr.tr("Open settings")
                            type: TextButton.Tonal
                            onClicked: root.openNexus()
                        }
                    }
                }
            }
        }
    }

    Item {
        id: detailOverlay

        anchors.fill: parent
        z: 100
        visible: root.detailEvent !== null || root.detailTask !== null

        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.35)

            MouseArea {
                anchors.fill: parent
                onClicked: root.closeDetail()
            }
        }

        StyledRect {
            id: detailCard

            anchors.centerIn: parent
            width: Math.min(460, detailOverlay.width - Tokens.padding.extraLarge * 2)
            implicitHeight: detailColumn.implicitHeight + Tokens.padding.large * 2

            color: Colours.tPalette.surfaceContainerHigh
            radius: Tokens.rounding.extraLarge

            MouseArea {
                anchors.fill: parent
            }

            ColumnLayout {
                id: detailColumn

                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    StyledRect {
                        implicitWidth: detailIcon.implicitHeight + Tokens.padding.small * 2
                        implicitHeight: implicitWidth
                        radius: Tokens.rounding.full
                        color: root.detailEvent ? Colours.palette.secondaryContainer : Colours.palette.primaryContainer

                        MaterialIcon {
                            id: detailIcon

                            anchors.centerIn: parent
                            text: root.detailEvent ? "event" : "checklist"
                            color: root.detailEvent ? Colours.palette.onSecondaryContainer : Colours.palette.onPrimaryContainer
                            fontStyle: Tokens.font.icon.medium
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: root.detailSourceLabel()
                            font: Tokens.font.label.medium
                            color: Colours.palette.onSurfaceVariant
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.detailEvent ? Tr.tr("Calendar event") : Tr.tr("Task")
                            font: Tokens.font.title.small
                            color: Colours.palette.onSurface
                        }
                    }

                    IconButton {
                        icon: "close"
                        type: IconButton.Text
                        isRound: true
                        onClicked: root.closeDetail()
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    visible: root.detailEvent !== null
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        text: root.detailEventValue("summary", "")
                        font: Tokens.font.title.builders.medium.weight(Font.DemiBold).build()
                        color: Colours.palette.onSurface
                        wrapMode: Text.WordWrap
                    }

                    RowLayout {
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            text: "schedule"
                            color: Colours.palette.primary
                            fontStyle: Tokens.font.icon.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.formatEventWhen(root.detailEvent)
                            color: Colours.palette.onSurfaceVariant
                            font: Tokens.font.body.small
                        }
                    }

                    RowLayout {
                        visible: root.detailEventValue("location", "").length > 0
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            text: "location_on"
                            color: Colours.palette.tertiary
                            fontStyle: Tokens.font.icon.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.detailEventValue("location", "")
                            color: Colours.palette.onSurfaceVariant
                            font: Tokens.font.body.small
                            wrapMode: Text.WordWrap
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: root.detailEventValue("description", "").length > 0
                        text: root.detailEventValue("description", "")
                        color: Colours.palette.onSurfaceVariant
                        font: Tokens.font.body.small
                        wrapMode: Text.WordWrap
                        maximumLineCount: 8
                        elide: Text.ElideRight
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    visible: root.detailTask !== null
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        text: root.detailTaskValue("content", "")
                        font: Tokens.font.title.builders.medium.weight(Font.DemiBold).build()
                        color: Colours.palette.onSurface
                        wrapMode: Text.WordWrap
                    }

                    RowLayout {
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            text: "schedule"
                            color: root.detailTaskValue("overdue", false) ? Colours.palette.error : Colours.palette.primary
                            fontStyle: Tokens.font.icon.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.taskDueLabel(root.detailTask)
                            color: root.detailTask ? root.dueColour(root.detailTask) : Colours.palette.onSurfaceVariant
                            font: Tokens.font.body.small
                        }
                    }

                    RowLayout {
                        spacing: Tokens.spacing.small

                        StyledText {
                            visible: text.length > 0
                            text: root.detailTaskValue("project", "")
                            color: Colours.palette.onSurfaceVariant
                            font: Tokens.font.label.small
                        }

                        StyledText {
                            visible: root.detailTaskValue("labels", []).length > 0
                            text: root.detailTaskValue("labels", []).join(", ")
                            color: Colours.palette.outline
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: root.detailTaskValue("description", "").length > 0
                        text: root.detailTaskValue("description", "")
                        color: Colours.palette.onSurfaceVariant
                        font: Tokens.font.body.small
                        wrapMode: Text.WordWrap
                        maximumLineCount: 6
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: root.detailTaskValue("readOnly", false)
                        text: Tr.tr("This task belongs to a read-only project and can only be completed in its own app.")
                        color: Colours.palette.tertiary
                        font: Tokens.font.body.small
                        wrapMode: Text.WordWrap
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Tokens.spacing.small
                    spacing: Tokens.spacing.small

                    TextButton {
                        visible: root.detailEvent !== null && root.isSafeUrl(root.detailEventValue("url", ""))
                        text: Tr.tr("Open link")
                        type: TextButton.Tonal
                        onClicked: root.openUrl(root.detailEventValue("url", ""))
                    }

                    TextButton {
                        visible: root.detailTask !== null && !root.detailTaskValue("readOnly", false)
                        text: Tr.tr("Complete")
                        type: TextButton.Tonal
                        onClicked: {
                            AgendaService.completeTask(root.detailTask.sourceId, root.detailTask.id);
                            root.closeDetail();
                        }
                    }

                    TextButton {
                        visible: root.detailTask !== null && root.isSafeUrl(root.detailTaskValue("url", ""))
                        text: Tr.tr("Open link")
                        type: TextButton.Text
                        onClicked: root.openUrl(root.detailTaskValue("url", ""))
                    }

                    Item {
                        Layout.fillWidth: true
                    }

                    TextButton {
                        text: Tr.tr("Close")
                        type: TextButton.Text
                        onClicked: root.closeDetail()
                    }
                }
            }
        }
    }
}
