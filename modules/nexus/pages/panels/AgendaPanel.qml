pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Scheme
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.modules.nexus.common

PageBase {
    id: root

    property bool calendarEditorOpen: false
    property int calendarEditIndex: -1
    property string calendarType: "ics"
    property string calendarName: ""
    property string calendarUrl: ""
    property string calendarUsername: ""
    property string calendarColor: ""
    property string calendarSecretKey: ""
    property string calendarSecret: ""
    property bool calendarSecretStored: false
    property string calendarFormError: ""

    property bool taskEditorOpen: false
    property int taskEditIndex: -1
    property string taskType: "local"
    property string taskName: ""
    property string taskUrl: ""
    property string taskUsername: ""
    property string taskReadOnlyProjects: ""
    property string taskSecretKey: ""
    property string taskSecret: ""
    property bool taskSecretStored: false
    property string taskFormError: ""

    function generateId(prefix: string): string {
        return `${prefix}-${Date.now().toString(36)}-${Math.floor(Math.random() * 0x1000000).toString(36)}`;
    }

    function parseProjectList(text: string): var {
        return text.split(",").map(item => item.trim()).filter(item => item.length > 0);
    }

    function calendarTypeLabel(type: string): string {
        if (type === "caldav")
            return "CalDAV";
        return "ICS / iCal";
    }

    function taskTypeLabel(type: string): string {
        switch (type) {
        case "todoist":
            return "Todoist";
        case "caldav":
            return "CalDAV Tasks";
        case "vikunja":
            return "Vikunja";
        case "ticktick":
            return "TickTick";
        default:
            return "Local (todo.txt)";
        }
    }

    function sanitizedHost(rawUrl: string): string {
        const match = /^[a-zA-Z][a-zA-Z0-9+.-]*:\/\/([^/?#]+)/.exec(rawUrl.trim());
        if (!match)
            return "";
        let host = match[1];
        const at = host.lastIndexOf("@");
        if (at >= 0)
            host = host.slice(at + 1);
        if (host.startsWith("[")) {
            const close = host.indexOf("]");
            if (close >= 0)
                host = host.slice(0, close + 1);
        } else {
            const colon = host.indexOf(":");
            if (colon >= 0)
                host = host.slice(0, colon);
        }
        return host.trim();
    }

    function defaultCalendarName(rawUrl: string): string {
        const host = root.sanitizedHost(rawUrl);
        return host.length > 0 ? host : Tr.tr("Calendar");
    }

    function calendarSourceSubtitle(source: var): string {
        if (!source)
            return "";
        if (!source.enabled)
            return Tr.tr("Disabled");
        if (source.url && source.url.length > 0)
            return `${root.calendarTypeLabel(source.type)} · ${source.url}`;
        return root.calendarTypeLabel(source.type);
    }

    function taskSourceSubtitle(source: var): string {
        if (!source)
            return "";
        if (!source.enabled)
            return Tr.tr("Disabled");
        if (source.url && source.url.length > 0)
            return `${root.taskTypeLabel(source.type)} · ${source.url}`;
        return root.taskTypeLabel(source.type);
    }

    function openCalendarEditor(index: int): void {
        root.calendarFormError = "";
        root.calendarEditIndex = index;
        root.calendarSecret = "";
        if (index >= 0) {
            const source = GlobalConfig.dashboard.agenda.calendarSources.at(index);
            root.calendarType = source.type || "ics";
            root.calendarName = source.name || "";
            root.calendarUrl = source.url || "";
            root.calendarUsername = source.username || "";
            root.calendarColor = source.color || "";
            root.calendarSecretKey = source.secretKey || "";
            root.calendarSecretStored = root.calendarSecretKey.length > 0 && AgendaService.hasSecret(root.calendarSecretKey);
        } else {
            root.calendarType = "ics";
            root.calendarName = "";
            root.calendarUrl = "";
            root.calendarUsername = "";
            root.calendarColor = "";
            root.calendarSecretKey = "";
            root.calendarSecretStored = false;
        }
        root.calendarEditorOpen = true;
        calendarTypeRow.active = root.calendarType === "caldav" ? caldavTypeItem : icsTypeItem;
    }

    function closeCalendarEditor(): void {
        root.calendarEditorOpen = false;
        root.calendarEditIndex = -1;
        root.calendarFormError = "";
        root.calendarSecret = "";
    }

    function saveCalendarSource(): void {
        const url = root.calendarUrl.trim();
        if (url.length === 0) {
            root.calendarFormError = Tr.tr("A URL or file path is required");
            return;
        }

        const isNew = root.calendarEditIndex < 0;
        const id = isNew ? root.generateId("calendar") : (GlobalConfig.dashboard.agenda.calendarSources.at(root.calendarEditIndex).id || root.generateId("calendar"));
        let secretKey = root.calendarSecretKey;
        if (root.calendarSecret.length > 0) {
            if (secretKey.length === 0)
                secretKey = `agenda-${id}`;
            if (!AgendaService.setSecret(secretKey, root.calendarSecret)) {
                root.calendarFormError = Tr.tr("Unable to store the secret");
                return;
            }
        }

        const name = root.calendarName.trim().length > 0 ? root.calendarName.trim() : root.defaultCalendarName(url);
        const username = root.calendarType === "caldav" ? root.calendarUsername.trim() : "";
        const color = root.calendarColor.trim();

        if (isNew) {
            const node = GlobalConfig.dashboard.agenda.calendarSources.insert({
                enabled: true,
                id: id,
                name: name,
                type: root.calendarType,
                url: url,
                username: username,
                color: color,
                secretKey: secretKey
            });
            if (node)
                node.secretKey = secretKey;
        } else {
            const source = GlobalConfig.dashboard.agenda.calendarSources.at(root.calendarEditIndex);
            if (source) {
                source.name = name;
                source.type = root.calendarType;
                source.url = url;
                source.username = username;
                source.color = color;
                source.secretKey = secretKey;
            }
        }
        root.closeCalendarEditor();
    }

    function removeCalendarSource(index: int): void {
        const source = GlobalConfig.dashboard.agenda.calendarSources.at(index);
        if (source && source.secretKey && source.secretKey.length > 0)
            AgendaService.deleteSecret(source.secretKey);
        GlobalConfig.dashboard.agenda.calendarSources.remove(index);
        if (root.calendarEditorOpen)
            root.closeCalendarEditor();
    }

    function openTaskEditor(index: int): void {
        root.taskFormError = "";
        root.taskEditIndex = index;
        root.taskSecret = "";
        if (index >= 0) {
            const source = GlobalConfig.dashboard.agenda.taskSources.at(index);
            root.taskType = source.type || "local";
            root.taskName = source.name || "";
            root.taskUrl = source.url || "";
            root.taskUsername = source.username || "";
            root.taskReadOnlyProjects = (source.readOnlyProjects ?? []).join(", ");
            root.taskSecretKey = source.secretKey || "";
            root.taskSecretStored = root.taskSecretKey.length > 0 && AgendaService.hasSecret(root.taskSecretKey);
        } else {
            root.taskType = "local";
            root.taskName = "";
            root.taskUrl = "";
            root.taskUsername = "";
            root.taskReadOnlyProjects = "";
            root.taskSecretKey = "";
            root.taskSecretStored = false;
        }
        root.taskEditorOpen = true;
        taskTypeRow.active = taskTypeItemFor(root.taskType);
    }

    function taskTypeItemFor(type: string): MenuItem {
        switch (type) {
        case "todoist":
            return todoistTypeItem;
        case "caldav":
            return caldavTaskTypeItem;
        case "vikunja":
            return vikunjaTypeItem;
        case "ticktick":
            return ticktickTypeItem;
        default:
            return localTypeItem;
        }
    }

    function taskTypeFromItem(item: MenuItem): string {
        if (item === todoistTypeItem)
            return "todoist";
        if (item === caldavTaskTypeItem)
            return "caldav";
        if (item === vikunjaTypeItem)
            return "vikunja";
        if (item === ticktickTypeItem)
            return "ticktick";
        return "local";
    }

    function closeTaskEditor(): void {
        root.taskEditorOpen = false;
        root.taskEditIndex = -1;
        root.taskFormError = "";
        root.taskSecret = "";
    }

    function saveTaskSource(): void {
        const type = root.taskType;
        const url = root.taskUrl.trim();
        if ((type === "caldav" || type === "vikunja") && url.length === 0) {
            root.taskFormError = Tr.tr("A URL is required for this task source");
            return;
        }
        if (type !== "local" && root.taskSecret.length === 0 && !root.taskSecretStored) {
            root.taskFormError = Tr.tr("An API token or password is required");
            return;
        }

        const isNew = root.taskEditIndex < 0;
        const id = isNew ? root.generateId("tasks") : (GlobalConfig.dashboard.agenda.taskSources.at(root.taskEditIndex).id || root.generateId("tasks"));
        const previousSecretKey = root.taskSecretKey;
        let secretKey = type === "local" ? "" : root.taskSecretKey;
        if (type === "local" && previousSecretKey.length > 0)
            AgendaService.deleteSecret(previousSecretKey);
        if (type !== "local" && root.taskSecret.length > 0) {
            if (secretKey.length === 0)
                secretKey = `agenda-${id}`;
            if (!AgendaService.setSecret(secretKey, root.taskSecret)) {
                root.taskFormError = Tr.tr("Unable to store the secret");
                return;
            }
        }

        const name = root.taskName.trim().length > 0 ? root.taskName.trim() : root.taskTypeLabel(type);
        const username = type === "caldav" ? root.taskUsername.trim() : "";
        const readOnlyProjects = root.parseProjectList(root.taskReadOnlyProjects);

        if (isNew) {
            const node = GlobalConfig.dashboard.agenda.taskSources.insert({
                enabled: true,
                id: id,
                name: name,
                type: type,
                url: url,
                username: username,
                secretKey: secretKey
            });
            if (node) {
                node.readOnlyProjects = readOnlyProjects;
                node.secretKey = secretKey;
            }
        } else {
            const source = GlobalConfig.dashboard.agenda.taskSources.at(root.taskEditIndex);
            if (source) {
                source.name = name;
                source.type = type;
                source.url = url;
                source.username = username;
                source.readOnlyProjects = readOnlyProjects;
                source.secretKey = secretKey;
            }
        }
        root.closeTaskEditor();
    }

    function removeTaskSource(index: int): void {
        const source = GlobalConfig.dashboard.agenda.taskSources.at(index);
        if (source && source.secretKey && source.secretKey.length > 0)
            AgendaService.deleteSecret(source.secretKey);
        GlobalConfig.dashboard.agenda.taskSources.remove(index);
        if (root.taskEditorOpen)
            root.closeTaskEditor();
    }

    title: Tr.tr("Agenda")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        Connections {
            function onSecretsChanged(): void {
                if (root.calendarEditorOpen && root.calendarSecretKey.length > 0)
                    root.calendarSecretStored = AgendaService.hasCachedSecret(root.calendarSecretKey);
                if (root.taskEditorOpen && root.taskSecretKey.length > 0)
                    root.taskSecretStored = AgendaService.hasCachedSecret(root.taskSecretKey);
            }

            target: AgendaService
        }

        SectionHeader {
            first: true
            text: Tr.tr("Display")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Show calendar")
            subtext: Tr.tr("Show the calendar pane in the agenda tab")
            checked: Config.dashboard.agenda.showCalendar
            onToggled: GlobalConfig.dashboard.agenda.showCalendar = checked
        }

        ToggleRow {
            last: true
            text: Tr.tr("Show tasks")
            subtext: Tr.tr("Show the tasks pane in the agenda tab")
            checked: Config.dashboard.agenda.showTasks
            onToggled: GlobalConfig.dashboard.agenda.showTasks = checked
        }

        SectionHeader {
            text: Tr.tr("Lookahead & refresh")
        }

        StepperRow {
            first: true
            label: Tr.tr("Calendar lookahead")
            subtext: Tr.tr("Days of events to display")
            value: GlobalConfig.dashboard.agenda.calendarDays
            from: 1
            to: 31
            stepSize: 1
            onMoved: v => GlobalConfig.dashboard.agenda.calendarDays = v
        }

        StepperRow {
            label: Tr.tr("Task lookahead")
            subtext: Tr.tr("Days ahead to include tasks")
            value: GlobalConfig.dashboard.agenda.taskDays
            from: 0
            to: 31
            stepSize: 1
            onMoved: v => GlobalConfig.dashboard.agenda.taskDays = v
        }

        StepperRow {
            last: true
            label: Tr.tr("Refresh interval")
            subtext: Tr.tr("Minutes between automatic refreshes")
            value: Math.max(1, Math.round(GlobalConfig.dashboard.agenda.refreshInterval / 60))
            from: 1
            to: 60
            stepSize: 1
            onMoved: v => GlobalConfig.dashboard.agenda.refreshInterval = v * 60
        }

        SectionHeader {
            text: Tr.tr("Calendar sources")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            visible: GlobalConfig.dashboard.agenda.calendarSources.count === 0 && !root.calendarEditorOpen
            text: Tr.tr("No calendar sources yet. Add an ICS feed, local calendar folder or CalDAV account.")
            color: Colours.palette.outline
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        Repeater {
            model: GlobalConfig.dashboard.agenda.calendarSources.values

            delegate: ConnectedRect {
                id: calendarSourceRow

                required property int index
                required property var modelData

                first: index === 0
                last: index === GlobalConfig.dashboard.agenda.calendarSources.count - 1
                Layout.fillWidth: true
                implicitHeight: sourceRow.implicitHeight + Tokens.padding.medium * 2

                RowLayout {
                    id: sourceRow

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.small

                    Rectangle {
                        implicitWidth: 12
                        implicitHeight: 12
                        radius: 6
                        color: {
                            const value = (calendarSourceRow.modelData.color || "").trim();
                            if (/^#[0-9a-fA-F]{6}$/.test(value))
                                return value;
                            return Colours.palette.primary;
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: calendarSourceRow.modelData.name && calendarSourceRow.modelData.name.length > 0 ? calendarSourceRow.modelData.name : calendarSourceRow.modelData.url
                            color: Qt.alpha(Colours.palette.onSurface, calendarSourceRow.modelData.enabled ? 1 : 0.5)
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.calendarSourceSubtitle(calendarSourceRow.modelData)
                            color: Colours.palette.outline
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                        }
                    }

                    StyledSwitch {
                        id: calendarSourceSwitch

                        checked: calendarSourceRow.modelData.enabled
                        font: Tokens.font.icon.medium
                        onToggled: calendarSourceRow.modelData.enabled = calendarSourceSwitch.checked
                    }

                    IconButton {
                        type: IconButton.Text
                        isRound: true
                        icon: "edit"
                        font: Tokens.font.icon.medium
                        onClicked: root.openCalendarEditor(calendarSourceRow.index)
                    }

                    IconButton {
                        type: IconButton.Text
                        isRound: true
                        icon: "delete"
                        inactiveOnColour: Colours.palette.error
                        font: Tokens.font.icon.medium
                        onClicked: root.removeCalendarSource(calendarSourceRow.index)
                    }
                }
            }
        }

        IconTextButton {
            Layout.alignment: Qt.AlignLeft
            icon: "add"
            text: Tr.tr("Add calendar")
            type: IconTextButton.Tonal
            onClicked: root.openCalendarEditor(-1)
        }

        StyledRect {
            Layout.fillWidth: true
            visible: root.calendarEditorOpen
            implicitHeight: calendarEditorColumn.implicitHeight + Tokens.padding.large * 2
            radius: Tokens.rounding.extraLarge
            color: Colours.tPalette.surfaceContainerHigh

            ColumnLayout {
                id: calendarEditorColumn

                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.small

                StyledText {
                    text: root.calendarEditIndex < 0 ? Tr.tr("Add calendar source") : Tr.tr("Edit calendar source")
                    font: Tokens.font.title.small
                    color: Colours.palette.onSurface
                }

                StyledTextField {
                    Layout.fillWidth: true
                    placeholderText: Tr.tr("Name")
                    text: root.calendarName
                    onTextEdited: root.calendarName = text
                }

                SelectRow {
                    id: calendarTypeRow

                    first: true
                    last: true
                    label: Tr.tr("Type")
                    fallbackText: root.calendarTypeLabel(root.calendarType)
                    fallbackIcon: "link"
                    onSelected: item => {
                        root.calendarType = item === caldavTypeItem ? "caldav" : "ics";
                    }

                    menuItems: [
                        MenuItem {
                            id: icsTypeItem

                            icon: "link"
                            text: Tr.tr("ICS / iCal")
                        },
                        MenuItem {
                            id: caldavTypeItem

                            icon: "dns"
                            text: Tr.tr("CalDAV")
                        }
                    ]
                }

                StyledTextField {
                    Layout.fillWidth: true
                    placeholderText: root.calendarType === "caldav" ? Tr.tr("CalDAV collection URL") : Tr.tr("ICS URL or file path")
                    supportingText: root.calendarType === "caldav" ? Tr.tr("CalDAV calendar collection URL") : Tr.tr("Use a secret iCal address, a local .ics file or a folder of .ics files")
                    text: root.calendarUrl
                    onTextEdited: root.calendarUrl = text
                }

                StyledTextField {
                    Layout.fillWidth: true
                    visible: root.calendarType === "caldav"
                    placeholderText: Tr.tr("Username (optional)")
                    supportingText: Tr.tr("Leave empty to use a Bearer token instead")
                    text: root.calendarUsername
                    onTextEdited: root.calendarUsername = text
                }

                StyledTextField {
                    Layout.fillWidth: true
                    placeholderText: Tr.tr("Password or token")
                    supportingText: root.calendarSecretStored ? Tr.tr("A secret is already stored. Leave empty to keep it.") : (root.calendarType === "caldav" ? Tr.tr("Stored securely, never written to shell.json") : Tr.tr("Optional for private feeds. Stored securely."))
                    leadingIcon: "key"
                    echoMode: TextInput.Password
                    text: root.calendarSecret
                    onTextEdited: root.calendarSecret = text
                }

                StyledTextField {
                    Layout.fillWidth: true
                    placeholderText: Tr.tr("Accent colour")
                    supportingText: Tr.tr("Optional hex colour, for example #4285f4")
                    text: root.calendarColor
                    onTextEdited: root.calendarColor = text
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.calendarFormError.length > 0
                    text: root.calendarFormError
                    color: Colours.palette.error
                    font: Tokens.font.label.small
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    Item {
                        Layout.fillWidth: true
                    }

                    TextButton {
                        text: Tr.trCtx("Cancel", "button")
                        type: TextButton.Text
                        onClicked: root.closeCalendarEditor()
                    }

                    TextButton {
                        text: Tr.trCtx("Save", "button")
                        type: TextButton.Tonal
                        onClicked: root.saveCalendarSource()
                    }
                }
            }
        }

        SectionHeader {
            text: Tr.tr("Task sources")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            visible: GlobalConfig.dashboard.agenda.taskSources.count === 0 && !root.taskEditorOpen
            text: Tr.tr("No task sources yet. Add a local todo.txt list, Todoist, CalDAV, Vikunja or TickTick.")
            color: Colours.palette.outline
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        Repeater {
            model: GlobalConfig.dashboard.agenda.taskSources.values

            delegate: ConnectedRect {
                id: taskSourceRow

                required property int index
                required property var modelData

                first: index === 0
                last: index === GlobalConfig.dashboard.agenda.taskSources.count - 1
                Layout.fillWidth: true
                implicitHeight: taskSourceLayout.implicitHeight + Tokens.padding.medium * 2

                RowLayout {
                    id: taskSourceLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.small

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: taskSourceRow.modelData.name && taskSourceRow.modelData.name.length > 0 ? taskSourceRow.modelData.name : root.taskTypeLabel(taskSourceRow.modelData.type)
                            color: Qt.alpha(Colours.palette.onSurface, taskSourceRow.modelData.enabled ? 1 : 0.5)
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.taskSourceSubtitle(taskSourceRow.modelData)
                            color: Colours.palette.outline
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                        }
                    }

                    StyledSwitch {
                        id: taskSourceSwitch

                        checked: taskSourceRow.modelData.enabled
                        font: Tokens.font.icon.medium
                        onToggled: taskSourceRow.modelData.enabled = taskSourceSwitch.checked
                    }

                    IconButton {
                        type: IconButton.Text
                        isRound: true
                        icon: "edit"
                        font: Tokens.font.icon.medium
                        onClicked: root.openTaskEditor(taskSourceRow.index)
                    }

                    IconButton {
                        type: IconButton.Text
                        isRound: true
                        icon: "delete"
                        inactiveOnColour: Colours.palette.error
                        font: Tokens.font.icon.medium
                        onClicked: root.removeTaskSource(taskSourceRow.index)
                    }
                }
            }
        }

        IconTextButton {
            Layout.alignment: Qt.AlignLeft
            icon: "add"
            text: Tr.tr("Add task source")
            type: IconTextButton.Tonal
            onClicked: root.openTaskEditor(-1)
        }

        StyledRect {
            Layout.fillWidth: true
            visible: root.taskEditorOpen
            implicitHeight: taskEditorColumn.implicitHeight + Tokens.padding.large * 2
            radius: Tokens.rounding.extraLarge
            color: Colours.tPalette.surfaceContainerHigh

            ColumnLayout {
                id: taskEditorColumn

                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.small

                StyledText {
                    text: root.taskEditIndex < 0 ? Tr.tr("Add task source") : Tr.tr("Edit task source")
                    font: Tokens.font.title.small
                    color: Colours.palette.onSurface
                }

                StyledTextField {
                    Layout.fillWidth: true
                    placeholderText: Tr.tr("Name")
                    text: root.taskName
                    onTextEdited: root.taskName = text
                }

                SelectRow {
                    id: taskTypeRow

                    first: true
                    last: true
                    label: Tr.tr("Type")
                    fallbackText: root.taskTypeLabel(root.taskType)
                    fallbackIcon: "checklist"
                    onSelected: item => {
                        root.taskType = root.taskTypeFromItem(item);
                    }

                    menuItems: [
                        MenuItem {
                            id: localTypeItem

                            icon: "description"
                            text: Tr.tr("Local (todo.txt)")
                        },
                        MenuItem {
                            id: todoistTypeItem

                            icon: "task_alt"
                            text: Tr.tr("Todoist")
                        },
                        MenuItem {
                            id: caldavTaskTypeItem

                            icon: "dns"
                            text: Tr.tr("CalDAV Tasks")
                        },
                        MenuItem {
                            id: vikunjaTypeItem

                            icon: "done_all"
                            text: Tr.tr("Vikunja")
                        },
                        MenuItem {
                            id: ticktickTypeItem

                            icon: "checklist"
                            text: Tr.tr("TickTick")
                        }
                    ]
                }

                StyledTextField {
                    Layout.fillWidth: true
                    placeholderText: {
                        if (root.taskType === "caldav")
                            return Tr.tr("CalDAV collection URL");
                        if (root.taskType === "vikunja")
                            return Tr.tr("Vikunja URL");
                        if (root.taskType === "local")
                            return Tr.tr("todo.txt path");
                        return Tr.tr("API base URL (optional)");
                    }
                    supportingText: {
                        if (root.taskType === "local")
                            return Tr.tr("Leave empty for the default path");
                        if (root.taskType === "caldav")
                            return Tr.tr("CalDAV collection URL for VTODO tasks");
                        if (root.taskType === "vikunja")
                            return Tr.tr("Base URL of your Vikunja instance");
                        return Tr.tr("Leave empty for the default service URL");
                    }
                    text: root.taskUrl
                    onTextEdited: root.taskUrl = text
                }

                StyledTextField {
                    Layout.fillWidth: true
                    visible: root.taskType === "caldav"
                    placeholderText: Tr.tr("Username (optional)")
                    supportingText: Tr.tr("Leave empty to use a Bearer token instead")
                    text: root.taskUsername
                    onTextEdited: root.taskUsername = text
                }

                StyledTextField {
                    Layout.fillWidth: true
                    visible: root.taskType !== "local"
                    placeholderText: Tr.tr("API token or password")
                    supportingText: root.taskSecretStored ? Tr.tr("A secret is already stored. Leave empty to keep it.") : Tr.tr("Stored securely, never written to shell.json")
                    leadingIcon: "key"
                    echoMode: TextInput.Password
                    text: root.taskSecret
                    onTextEdited: root.taskSecret = text
                }

                StyledTextField {
                    Layout.fillWidth: true
                    visible: root.taskType !== "local"
                    placeholderText: Tr.tr("Read-only projects")
                    supportingText: Tr.tr("Comma-separated project names that cannot be completed here")
                    text: root.taskReadOnlyProjects
                    onTextEdited: root.taskReadOnlyProjects = text
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.taskFormError.length > 0
                    text: root.taskFormError
                    color: Colours.palette.error
                    font: Tokens.font.label.small
                    wrapMode: Text.WordWrap
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    Item {
                        Layout.fillWidth: true
                    }

                    TextButton {
                        text: Tr.trCtx("Cancel", "button")
                        type: TextButton.Text
                        onClicked: root.closeTaskEditor()
                    }

                    TextButton {
                        text: Tr.trCtx("Save", "button")
                        type: TextButton.Tonal
                        onClicked: root.saveTaskSource()
                    }
                }
            }
        }
    }
}
