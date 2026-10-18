pragma ComponentBehavior: Bound

import "../dashboard/dash"
import qs.components
import qs.components.containers
import qs.components.controls
import qs.components.effects
import qs.components.filedialog
import qs.services
import qs.utils
import Caelestia.Config
import Caelestia.I18n
import Caelestia
import Quickshell
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Qt5Compat.GraphicalEffects

Item {
    id: root

    anchors.fill: parent

    signal closeRequested

    Component.onCompleted: Ai.refreshOllama()

    property bool busy: false
    property bool showHistory: false
    property color surface: Colours.palette.m3surfaceContainerHigh

    Connections {
        target: Ai

        function onMessageUpdated(): void {
            root.refreshBusy();
        }

        function onMessagesChanged(): void {
            root.refreshBusy();
        }
    }

    function refreshBusy(): void {
        const m = Ai.messageByID[Ai.messageIDs[Ai.messageIDs.length - 1]];
        busy = !!m && m.role === "assistant" && !m.done;
    }

    FileDialog {
        id: attachPicker

        title: qsTr("Attach a file")
        onAccepted: path => Ai.attachFile(path)
    }

    DropArea {
        anchors.fill: parent
        onDropped: drop => {
            if (drop.hasUrls)
                Ai.attachFile(drop.urls[0].toString());
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Compact header
        StyledRect {
            Layout.fillWidth: true
            implicitHeight: headerRow.implicitHeight + Tokens.padding.small * 2

            color: "transparent"

            RowLayout {
                id: headerRow
                anchors.fill: parent
                anchors.margins: Tokens.padding.small
                spacing: Tokens.spacing.medium

                Item {
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48

                    BitMascot {
                        anchors.centerIn: parent
                        width: 64
                        height: 64
                        scale: 0.7
                        mood: Ai.awaiting ? "waiting" : root.busy ? "working" : "idle"
                        tool: ""
                    }
                }

                ColumnLayout {
                    spacing: 0

                    StyledText {
                        text: Bit.name
                        font: Tokens.font.clock.size(Tokens.font.title.medium.pointSize).weight(Font.Bold).build()
                        color: Colours.palette.m3onSurface
                    }

                    StyledText {
                        text: (Ai.awaiting ? qsTr("Waiting for you") : root.busy ? qsTr("Thinking…") : qsTr("Ready")) + (Ai.persona ? ` · ${Ai.persona}` : "") + (Ai.tokenCount.total > 0 ? ` · ${root.formatTokens(Ai.tokenCount.total)} tokens` : "") + (Ai.sessionCost > 0 ? ` · ~$${Ai.sessionCost.toFixed(3)}` : "")
                        font: Tokens.font.label.small
                        color: root.busy ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                    }
                }

                Item { Layout.fillWidth: true }

                // Provider switcher
                SplitButton {
                    id: providerSelector

                    type: SplitButton.Tonal
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.small
                    stateLayer.disabled: true

                    menuItems: providerVariants.instances
                    fallbackText: Tr.tr("No Provider")

                    label.Layout.maximumWidth: 100
                    label.elide: Text.ElideRight

                    menu.onItemSelected: item => Ai.setProvider(item.modelData)
                    menu.attachTo: providerSelector
                    menu.surfaceColor: Qt.tint(Colours.palette.m3surfaceContainerHighest, Qt.alpha(Colours.palette.m3primary, 0.1))
                    menu.activeColor: Colours.palette.m3primaryContainer
                    menu.onActiveColor: Colours.palette.m3onPrimaryContainer
                    menu.attachSideX: Menu.Left
                    menu.thisSideX: Menu.Left
                    menu.parent: root

                    // Menu assigns `active` on click, which would kill a plain binding
                    Binding {
                        target: providerSelector
                        property: "active"
                        value: providerSelector.menuItems.find(m => m.modelData === Ai.currentProvider) ?? providerSelector.menuItems[0] ?? null
                    }

                    Variants {
                        id: providerVariants

                        model: Ai.providers

                        MenuItem {
                            required property string modelData

                            text: Ai.providerNames[modelData] ?? modelData
                        }
                    }
                }

                // Model switcher
                SplitButton {
                    id: modelSelector

                    type: SplitButton.Tonal
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.small
                    stateLayer.disabled: true

                    menuItems: modelVariants.instances
                    fallbackText: qsTr("No Model")

                    label.Layout.maximumWidth: 130
                    label.elide: Text.ElideRight

                    menu.onItemSelected: item => Ai.setModel(item.modelData)
                    menu.attachTo: modelSelector
                    menu.surfaceColor: Qt.tint(Colours.palette.m3surfaceContainerHighest, Qt.alpha(Colours.palette.m3primary, 0.1))
                    menu.activeColor: Colours.palette.m3primaryContainer
                    menu.onActiveColor: Colours.palette.m3onPrimaryContainer
                    menu.attachSideX: Menu.Left
                    menu.thisSideX: Menu.Left
                    menu.parent: root

                    Binding {
                        target: modelSelector
                        property: "active"
                        value: modelSelector.menuItems.find(m => m.modelData === Ai.currentModelId) ?? modelSelector.menuItems[0] ?? null
                    }

                    Variants {
                        id: modelVariants

                        model: Ai.modelsOf(Ai.currentProvider)

                        MenuItem {
                            required property string modelData

                            text: Ai.models[modelData].name
                        }
                    }
                }

                IconButton {
                    icon: "history"
                    type: IconButton.Text
                    onClicked: root.showHistory = !root.showHistory
                }

                IconButton {
                    icon: "close"
                    type: IconButton.Text
                    onClicked: root.closeRequested()
                }
            }
        }

        // Messages area
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            StyledListView {
                id: messageList

                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.large
                anchors.rightMargin: Tokens.padding.large
                anchors.topMargin: Tokens.padding.medium
                anchors.bottomMargin: Tokens.padding.small

                clip: true
                spacing: Tokens.spacing.small

                model: Ai.messageIDs

                delegate: MessageItem {
                    required property var modelData

                    width: messageList.width
                    messageId: modelData
                }

                onCountChanged: Qt.callLater(() => {
                    messageList.positionViewAtEnd();
                })
            }

            // Empty state
            ColumnLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.large
                anchors.rightMargin: Tokens.padding.large
                visible: Ai.messageIDs.length === 0
                spacing: Tokens.spacing.small

                BitMascot {
                    Layout.preferredWidth: 72
                    Layout.preferredHeight: 72
                    Layout.bottomMargin: Tokens.spacing.small
                    mood: "idle"
                    tool: ""
                    scale: 1.25
                    transformOrigin: Item.BottomLeft
                }

                StyledText {
                    text: qsTr("Hi, I'm %1.").arg(Bit.name)
                    font: Tokens.font.clock.size(Tokens.font.headline.large.pointSize).weight(Font.Bold).build()
                    color: Colours.palette.m3onSurface
                }

                StyledText {
                    Layout.bottomMargin: Tokens.spacing.normal
                    text: qsTr("What are we working on?")
                    font: Tokens.font.body.large
                    color: Colours.palette.m3onSurfaceVariant
                }

                Repeater {
                    model: Quickshell.clipboardText.trim().length > 0 ? [
                        {
                            icon: "content_paste",
                            text: qsTr("Explain what I copied"),
                            send: "Explain this:\n\n"
                        },
                        {
                            icon: "translate",
                            text: qsTr("Translate what I copied"),
                            send: "Translate this to English:\n\n"
                        },
                        {
                            icon: "summarize",
                            text: qsTr("Summarize what I copied"),
                            send: "Summarize this:\n\n"
                        }
                    ] : []

                    StyledRect {
                        id: clipChip

                        required property var modelData

                        implicitWidth: clipRow.implicitWidth + Tokens.padding.large * 2
                        implicitHeight: clipRow.implicitHeight + Tokens.padding.medium * 2
                        radius: Tokens.rounding.full
                        color: Qt.alpha(Colours.palette.m3tertiary, 0.12)

                        StateLayer {
                            color: Colours.palette.m3tertiary
                            onClicked: Ai.sendUserMessage(clipChip.modelData.send + Quickshell.clipboardText.slice(0, 4000))
                        }

                        RowLayout {
                            id: clipRow

                            anchors.centerIn: parent
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                text: clipChip.modelData.icon
                                color: Colours.palette.m3tertiary
                                fontStyle: Tokens.font.icon.small
                            }

                            StyledText {
                                text: clipChip.modelData.text
                                font: Tokens.font.body.medium
                                color: Colours.palette.m3onSurface
                            }
                        }
                    }
                }

                Repeater {
                    model: [
                        {
                            icon: "event_note",
                            text: qsTr("Plan my day")
                        },
                        {
                            icon: "bug_report",
                            text: qsTr("Explain an error message")
                        },
                        {
                            icon: "terminal",
                            text: qsTr("Write a shell script")
                        },
                        {
                            icon: "keyboard_command_key",
                            text: qsTr("Show commands"),
                            send: "/help"
                        }
                    ]

                    StyledRect {
                        id: starter

                        required property var modelData

                        implicitWidth: starterRow.implicitWidth + Tokens.padding.large * 2
                        implicitHeight: starterRow.implicitHeight + Tokens.padding.medium * 2
                        radius: Tokens.rounding.full
                        color: Qt.alpha(Colours.palette.m3primary, 0.1)

                        StateLayer {
                            color: Colours.palette.m3primary
                            onClicked: root.submit(starter.modelData.send ?? starter.modelData.text)
                        }

                        RowLayout {
                            id: starterRow

                            anchors.centerIn: parent
                            spacing: Tokens.spacing.small

                            MaterialIcon {
                                text: starter.modelData.icon
                                color: Colours.palette.m3primary
                                fontStyle: Tokens.font.icon.small
                            }

                            StyledText {
                                text: starter.modelData.text
                                font: Tokens.font.body.medium
                                color: Colours.palette.m3onSurface
                            }
                        }
                    }
                }
            }

            // Saved chats
            StyledRect {
                anchors.fill: parent
                visible: root.showHistory
                color: root.surface
                z: 3

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large
                    spacing: Tokens.spacing.small

                    RowLayout {
                        Layout.fillWidth: true

                        StyledText {
                            Layout.fillWidth: true
                            text: qsTr("Saved chats")
                            font: Tokens.font.title.small
                            color: Colours.palette.m3onSurface
                        }

                        TextButton {
                            text: qsTr("Save current")
                            type: TextButton.Tonal
                            onClicked: Ai.runCommand("/save")
                        }

                        TextButton {
                            text: qsTr("New chat")
                            type: TextButton.Tonal
                            onClicked: {
                                Ai.runCommand("/clear");
                                root.showHistory = false;
                            }
                        }
                    }

                    StyledTextField {
                        id: historySearch

                        Layout.fillWidth: true
                        font.pointSize: Tokens.font.body.small.pointSize
                        placeholderText: qsTr("Search your chats")
                        onTextChanged: Ai.searchChats(text)
                        onVisibleChanged: if (!visible)
                            text = ""
                    }

                    StyledText {
                        visible: historyList.count === 0
                        text: historySearch.text ? qsTr("No chat contains that") : qsTr("Nothing saved yet")
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    StyledListView {
                        id: historyList

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 2
                        model: historySearch.text ? Ai.searchHits : Ai.savedChats

                        delegate: StyledRect {
                            id: chatRow

                            required property string modelData
                            readonly property string name: Ai.chatName(modelData)

                            width: ListView.view.width
                            implicitHeight: 40
                            radius: Tokens.rounding.small
                            color: "transparent"

                            StateLayer {
                                onClicked: {
                                    Ai.loadChat(chatRow.name);
                                    root.showHistory = false;
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.padding.medium
                                anchors.rightMargin: Tokens.padding.small

                                MaterialIcon {
                                    text: chatRow.name === "lastSession" ? "schedule" : "chat_bubble"
                                    color: Colours.palette.m3primary
                                    fontStyle: Tokens.font.icon.small
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: chatRow.name === "lastSession" ? qsTr("Last session") : chatRow.name
                                    color: Colours.palette.m3onSurface
                                }

                                IconButton {
                                    icon: "delete"
                                    type: IconButton.Text
                                    font: Tokens.font.icon.small
                                    onClicked: Ai.runCommand(`/delete ${chatRow.name}`)
                                }
                            }
                        }
                    }
                }
            }

            // Edge fades so scrolled text melts into the bubble
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 18
                gradient: Gradient {
                    GradientStop { position: 0; color: root.surface }
                    GradientStop { position: 1; color: Qt.alpha(root.surface, 0) }
                }
            }

            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                height: 18
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.alpha(root.surface, 0) }
                    GradientStop { position: 1; color: root.surface }
                }
            }
        }

        // Input area with status
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: inputColumn.height
            Layout.minimumHeight: inputColumn.height
            Layout.topMargin: Tokens.padding.medium

            ColumnLayout {
                id: inputColumn
                width: parent.width
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.small

                // Compact status bar / inline API key entry
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small
                    visible: !Ai.currentModelHasApiKey

                    MaterialIcon {
                        text: "warning"
                        color: Colours.palette.m3error
                        fontStyle: Tokens.font.icon.small
                    }

                    StyledTextField {
                        id: apiKeyField

                        Layout.fillWidth: true
                        font.pointSize: Tokens.font.body.small.pointSize
                        placeholderText: qsTr("API key required — paste it here")
                        echoMode: TextInput.Password

                        onAccepted: root.saveApiKey()
                    }

                    IconButton {
                        icon: "check"
                        type: IconButton.Text
                        disabled: apiKeyField.text.trim().length === 0
                        onClicked: root.saveApiKey()
                    }
                }

                // Pending attachment
                StyledRect {
                    Layout.alignment: Qt.AlignLeft
                    visible: Ai.pendingFilePath.length > 0
                    implicitWidth: Math.min(parent.width, attachRow.implicitWidth + Tokens.padding.medium * 2)
                    implicitHeight: attachRow.implicitHeight + Tokens.padding.small
                    radius: Tokens.rounding.full
                    color: Qt.alpha(Colours.palette.m3tertiary, 0.14)

                    RowLayout {
                        id: attachRow

                        anchors.centerIn: parent
                        width: parent.width - Tokens.padding.medium * 2
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            text: "attach_file"
                            color: Colours.palette.m3tertiary
                            fontStyle: Tokens.font.icon.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideMiddle
                            text: Ai.pendingFilePath.split("/").pop()
                            color: Colours.palette.m3onSurface
                            font.pointSize: Tokens.font.body.small.pointSize
                        }

                        IconButton {
                            icon: "close"
                            type: IconButton.Text
                            font: Tokens.font.icon.small
                            onClicked: Ai.pendingFilePath = ""
                        }
                    }
                }

                // Slash-command suggestions
                StyledRect {
                    Layout.fillWidth: true
                    visible: root.cmdMatches.length > 0
                    implicitHeight: suggestColumn.implicitHeight + Tokens.padding.small * 2
                    color: Colours.palette.m3surfaceContainerLowest
                    radius: Tokens.rounding.medium

                    ColumnLayout {
                        id: suggestColumn

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: Tokens.padding.small
                        spacing: 0

                        Repeater {
                            model: root.cmdMatches

                            StyledRect {
                                id: cmdRow

                                required property var modelData
                                required property int index

                                Layout.fillWidth: true
                                implicitHeight: Math.max(cmdName.implicitHeight, cmdDesc.height) + Tokens.padding.small * 2
                                radius: Tokens.rounding.small
                                color: cmdMouse.containsMouse ? Qt.alpha(Colours.palette.m3primary, 0.16) : index === 0 ? Qt.alpha(Colours.palette.m3primary, 0.08) : "transparent"

                                RowLayout {
                                    id: cmdLine

                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: Tokens.padding.medium
                                    anchors.rightMargin: Tokens.padding.medium
                                    spacing: Tokens.spacing.medium

                                    StyledText {
                                        id: cmdName

                                        Layout.preferredWidth: 92
                                        Layout.alignment: Qt.AlignTop
                                        text: `/${cmdRow.modelData.name}`
                                        color: Colours.palette.m3primary
                                        font: Tokens.font.mono.small
                                    }

                                    StyledText {
                                        id: cmdDesc

                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignTop
                                        wrapMode: Text.Wrap
                                        text: `${cmdRow.modelData.hint} ${cmdRow.modelData.desc}`.trim()
                                        color: Colours.palette.m3onSurfaceVariant
                                        font.pointSize: Tokens.font.body.small.pointSize
                                    }

                                    StyledText {
                                        visible: cmdRow.index === 0
                                        Layout.alignment: Qt.AlignTop
                                        text: "Tab"
                                        color: Colours.palette.m3outline
                                        font: Tokens.font.mono.small
                                    }
                                }

                                MouseArea {
                                    id: cmdMouse

                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.completeCommand(cmdRow.modelData)
                                }
                            }
                        }
                    }
                }

                // Input row
                StyledRect {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 48

                    color: Colours.palette.m3surfaceContainer
                    radius: Tokens.rounding.full
                    border.width: 1
                    border.color: inputField.activeFocus ? Colours.palette.m3primary : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Tokens.padding.large
                        anchors.rightMargin: Tokens.padding.small
                        spacing: Tokens.spacing.small

                        TextInput {
                            id: inputField

                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            color: Colours.palette.m3onSurface
                            font.pointSize: Tokens.font.body.medium.pointSize
                            verticalAlignment: TextInput.AlignVCenter

                            focus: true
                            activeFocusOnTab: true

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                text: qsTr("Message %1, or type / for commands").arg(Bit.name)
                                color: Colours.palette.m3outline
                                font: inputField.font
                                visible: !inputField.text && !inputField.activeFocus
                            }

                            Keys.onTabPressed: event => {
                                if (root.cmdMatches.length > 0) root.completeCommand(root.cmdMatches[0]);
                                event.accepted = true;
                            }

                            Keys.onReturnPressed: event => {
                                if (event.modifiers & Qt.ShiftModifier) {
                                    return;
                                }
                                sendMessage();
                                event.accepted = true;
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.IBeamCursor
                                acceptedButtons: Qt.NoButton
                            }
                        }

                        IconButton {
                            icon: Voice.state === "listening" ? "stop_circle" : Voice.state === "thinking" ? "hourglass_top" : "mic"
                            type: Voice.state === "listening" ? IconButton.Tonal : IconButton.Text
                            disabled: Voice.state === "thinking"
                            onClicked: Voice.toggle()
                        }

                        IconButton {
                            icon: "attach_file"
                            type: IconButton.Text
                            onClicked: attachPicker.open()
                        }

                        IconButton {
                            readonly property bool stopMode: Ai.busy && inputField.text.trim().length === 0

                            Layout.preferredWidth: 40
                            Layout.preferredHeight: 40
                            icon: stopMode ? "stop" : "send"
                            type: IconButton.Filled
                            disabled: !stopMode && inputField.text.trim().length === 0
                            onClicked: stopMode ? Ai.stop() : sendMessage()
                        }
                    }
                }
            }
        }
    }

    readonly property var cmdMatches: {
        const t = inputField.text;
        if (!t.startsWith("/") || t.includes(" ")) return [];
        const q = t.slice(1).toLowerCase();
        const routines = Object.keys(Ai.routines).map(n => ({name: n, hint: "", desc: qsTr("routine: %1").arg(Ai.routines[n].join("; "))}));
        return [...Ai.commands, ...routines].filter(c => c.name.startsWith(q)).slice(0, 6);
    }

    function completeCommand(c): void {
        inputField.text = `/${c.name}${c.hint ? " " : ""}`;
        inputField.cursorPosition = inputField.text.length;
        inputField.forceActiveFocus();
    }

    function editFrom(i: int): void {
        const text = Ai.messageByID[Ai.messageIDs[i]]?.rawContent ?? "";
        Ai.dropFrom(i);
        inputField.text = text;
        inputField.cursorPosition = text.length;
        inputField.forceActiveFocus();
    }

    function formatTokens(n: int): string {
        return n >= 1000 ? `${(n / 1000).toFixed(1)}k` : String(n);
    }

    function submit(message: string): void {
        if (!Ai.runCommand(message))
            Ai.sendUserMessage(message);
    }

    function sendMessage() {
        const message = inputField.text.trim();
        if (message.length === 0) return;

        submit(message);
        inputField.text = "";
    }

    function saveApiKey() {
        if (apiKeyField.text.trim().length === 0) return;

        Ai.setApiKey(apiKeyField.text);
        apiKeyField.text = "";
    }

    // Message item component
    component MessageItem: Item {
        id: messageItem

        required property string messageId
        required property int index

        // Revision counter to force binding updates
        property int revision: 0

        // Direct property binding to the message object with revision dependency
        readonly property var message: {
            revision;
            return Ai.messageByID[messageItem.messageId];
        }

                // Extract properties with revision dependency to ensure reactivity
        readonly property string messageContent: {
            revision;
            return message?.content ?? "";
        }
        readonly property string messageRole: {
            revision;
            return message?.role ?? "";
        }
        readonly property bool messageThinking: {
            revision;
            return message?.thinking ?? false;
        }
        readonly property bool messageDone: {
            revision;
            return message?.done ?? false;
        }
        readonly property string messageModel: {
            revision;
            return message?.model ?? "";
        }

        readonly property bool pendingApproval: {
            revision;
            return message?.functionPending ?? false;
        }

        readonly property string meta: {
            revision;
            if (!message || isUser || !message.model) return "";
            const secs = message.doneAt > 0 ? ` · ${((message.doneAt - message.startedAt) / 1000).toFixed(1)}s` : "";
            return (Ai.models[message.model]?.name ?? message.model) + (message.startedAt > 0 ? secs : "");
        }

        readonly property bool isUser: messageRole === "user"
        readonly property bool isInterface: messageRole === "interface"

        // Mascot only leads a run of Coco replies
        readonly property bool showMascot: {
            revision;
            return !isUser && !isInterface && Ai.messageByID[Ai.messageIDs[index - 1]]?.role !== messageRole;
        }

        // Prose and fenced code blocks, so code gets its own card with a copy button
        readonly property var segments: {
            if (isUser || isInterface) return [{code: false, text: messageContent}];
            return messageContent.split("```").map((t, i) => {
                if (i % 2 === 0) return {code: false, text: t.replace(/^#{1,6}\s+(.*)$/gm, "**$1**\n")};
                const nl = t.indexOf("\n");
                return {code: true, lang: (nl < 0 ? t : t.slice(0, nl)).trim(), text: nl < 0 ? "" : t.slice(nl + 1).replace(/\n$/, "")};
            }).filter(x => x.code || x.text.trim().length > 0);
        }
        readonly property bool hasCode: segments.some(x => x.code)

        // Command output: "Title:" line, "- /cmd [hint] — desc" rows, anything else as plain text
        readonly property var noticeLines: {
            if (!isInterface) return [];
            return messageContent.split("\n").filter(l => l.trim().length).map((l, i) => {
                const m = l.match(/^- (\/\S+)\s*(.*?)\s*— (.*)$/);
                if (m) return {kind: "cmd", cmd: m[1], hint: m[2], desc: m[3]};
                return {kind: i === 0 && l.endsWith(":") ? "title" : "text", text: l.replace(/^- /, "\u2022 ")};
            });
        }

        visible: message !== undefined
        implicitHeight: visible ? (isInterface ? noticeCard.implicitHeight : messageBubble.implicitHeight) + Tokens.spacing.small : 0

        // Listen for message updates and increment revision to trigger re-evaluation
        Connections {
            target: Ai
            function onMessageUpdated(msgId) {
                if (msgId === messageItem.messageId) {
                    messageItem.revision++;
                }
            }
            function onMessagesChanged() {
                messageItem.revision++;
            }
        }

        BitMascot {
            visible: messageItem.showMascot
            width: 64
            height: 64
            scale: 0.55
            transformOrigin: Item.TopLeft
            x: -3
            y: -3
            mood: messageItem.messageDone ? "idle" : "working"
            tool: ""
        }

        // Command / system output card
        StyledRect {
            id: noticeCard

            visible: isInterface
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 38

            implicitHeight: noticeColumn.implicitHeight + Tokens.padding.medium * 2
            color: Colours.palette.m3surfaceContainerLowest
            radius: Tokens.rounding.medium

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: Tokens.padding.small
                width: 3
                radius: 2
                color: Colours.palette.m3tertiary
            }

            ColumnLayout {
                id: noticeColumn

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: Tokens.padding.large
                anchors.rightMargin: Tokens.padding.medium
                anchors.topMargin: Tokens.padding.medium
                spacing: 4

                Repeater {
                    model: messageItem.noticeLines

                    RowLayout {
                        id: noticeRow

                        required property var modelData

                        Layout.fillWidth: true
                        spacing: Tokens.spacing.medium

                        StyledText {
                            visible: noticeRow.modelData.kind === "cmd"
                            Layout.preferredWidth: 92
                            Layout.alignment: Qt.AlignTop
                            text: noticeRow.modelData.cmd ?? ""
                            color: Colours.palette.m3primary
                            font: Tokens.font.mono.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignTop
                            wrapMode: Text.Wrap
                            textFormat: noticeRow.modelData.kind === "cmd" ? Text.StyledText : Text.PlainText
                            text: noticeRow.modelData.kind === "cmd"
                                ? (noticeRow.modelData.hint ? `<font color="${Colours.palette.m3outline}">${noticeRow.modelData.hint.replace(/&/g, "&amp;").replace(/</g, "&lt;")}</font> ` : "") + noticeRow.modelData.desc.replace(/&/g, "&amp;").replace(/</g, "&lt;")
                                : noticeRow.modelData.text
                            color: noticeRow.modelData.kind === "title" ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
                            font.pointSize: Tokens.font.body.small.pointSize
                            font.weight: noticeRow.modelData.kind === "title" ? Font.DemiBold : Font.Normal
                        }
                    }
                }
            }
        }

        HoverHandler {
            id: itemHover
        }

        // Hover actions
        StyledRect {
            id: actions

            z: 2
            anchors.top: messageBubble.top
            anchors.topMargin: -12
            anchors.left: isUser ? undefined : messageBubble.left
            anchors.leftMargin: Tokens.padding.small
            anchors.right: isUser ? messageBubble.right : undefined
            anchors.rightMargin: Tokens.padding.small
            visible: !isInterface && messageDone && messageContent.length > 0
            opacity: itemHover.hovered || actionsHover.hovered ? 1 : 0
            implicitWidth: actionRow.implicitWidth + Tokens.padding.small
            implicitHeight: actionRow.implicitHeight + 2
            radius: Tokens.rounding.full
            color: Colours.palette.m3surfaceContainer
            border.width: 1
            border.color: Colours.palette.m3outlineVariant

            Behavior on opacity {
                NumberAnimation {
                    duration: 120
                }
            }

            HoverHandler {
                id: actionsHover
            }

            Row {
                id: actionRow

                anchors.centerIn: parent
                spacing: 0

                StyledText {
                    visible: messageItem.meta.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: Tokens.padding.small
                    rightPadding: Tokens.padding.small
                    text: messageItem.meta
                    color: Colours.palette.m3outline
                    font: Tokens.font.mono.small
                }

                IconButton {
                    visible: isUser && !messageItem.message?.functionName && !Ai.busy
                    icon: "edit"
                    type: IconButton.Text
                    font: Tokens.font.icon.small
                    onClicked: root.editFrom(messageItem.index)
                }

                IconButton {
                    icon: "content_copy"
                    type: IconButton.Text
                    font: Tokens.font.icon.small
                    onClicked: Quickshell.clipboardText = messageItem.message?.rawContent ?? ""
                }

                IconButton {
                    visible: !isUser && messageItem.index === Ai.messageIDs.length - 1 && !Ai.busy
                    icon: "refresh"
                    type: IconButton.Text
                    font: Tokens.font.icon.small
                    onClicked: Ai.runCommand("/retry")
                }

                IconButton {
                    visible: !isUser && messageItem.index === Ai.messageIDs.length - 1 && !Ai.busy
                    icon: "fast_forward"
                    type: IconButton.Text
                    font: Tokens.font.icon.small
                    onClicked: Ai.sendUserMessage(qsTr("Continue"))
                }
            }
        }

        // Message bubble
        StyledRect {
            id: messageBubble

            visible: !isInterface
            anchors.left: isUser ? undefined : parent.left
            anchors.leftMargin: isUser ? 0 : 38
            anchors.right: isUser ? parent.right : undefined

            implicitWidth: {
                const maxWidth = isUser ? parent.width * 0.8 : parent.width - 38;
                if (messageContent.length === 0)
                    return 60; // thinking dots
                if (hasCode || pendingApproval)
                    return maxWidth;
                return Math.min(maxWidth, Math.max(60, widthProbe.implicitWidth + Tokens.padding.medium * 2));
            }
            implicitHeight: messageContent.length > 0 ? segColumn.height + Tokens.padding.medium * 2 : 32

            color: isUser ? Colours.palette.m3primaryContainer : Colours.palette.m3surfaceContainerHighest
            radius: Tokens.rounding.large
            bottomRightRadius: isUser ? 6 : Tokens.rounding.large
            bottomLeftRadius: isUser ? Tokens.rounding.large : 6

            StyledText {
                id: widthProbe

                visible: false
                text: messageContent
                textFormat: Text.PlainText
                font.pointSize: Tokens.font.body.medium.pointSize
            }

            Column {
                id: segColumn

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.small
                visible: messageContent.length > 0

                Repeater {
                    model: messageItem.segments

                    Item {
                        id: seg

                        required property var modelData

                        width: segColumn.width
                        height: modelData.code ? codeCard.height : prose.height

                        StyledText {
                            id: prose

                            visible: !seg.modelData.code
                            width: parent.width
                            text: seg.modelData.text
                            color: isUser ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                            wrapMode: Text.Wrap
                            textFormat: isUser ? Text.PlainText : Text.MarkdownText
                            font.pointSize: Tokens.font.body.medium.pointSize
                        }

                        StyledRect {
                            id: codeCard

                            property bool copied: false

                            visible: seg.modelData.code
                            width: parent.width
                            height: codeHead.height + codeBody.height + Tokens.padding.medium
                            color: Colours.palette.m3surfaceContainerLowest
                            radius: Tokens.rounding.medium

                            Timer {
                                id: copiedReset

                                interval: 1500
                                onTriggered: codeCard.copied = false
                            }

                            Item {
                                id: codeHead

                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                height: copyBtn.height

                                StyledText {
                                    anchors.left: parent.left
                                    anchors.leftMargin: Tokens.padding.medium
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: seg.modelData.lang ?? ""
                                    color: Colours.palette.m3outline
                                    font: Tokens.font.mono.small
                                }

                                IconButton {
                                    id: copyBtn

                                    anchors.right: parent.right
                                    anchors.rightMargin: Tokens.padding.extraSmall
                                    icon: codeCard.copied ? "check" : "content_copy"
                                    type: IconButton.Text
                                    font: Tokens.font.icon.small
                                    onClicked: {
                                        Quickshell.clipboardText = seg.modelData.text;
                                        codeCard.copied = true;
                                        copiedReset.restart();
                                    }
                                }
                            }

                            StyledText {
                                id: codeBody

                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: codeHead.bottom
                                anchors.leftMargin: Tokens.padding.medium
                                anchors.rightMargin: Tokens.padding.medium
                                text: seg.modelData.text
                                color: Colours.palette.m3onSurface
                                wrapMode: Text.WrapAnywhere
                                font: Tokens.font.mono.small
                            }
                        }
                    }
                }

                Row {
                    visible: messageItem.pendingApproval
                    spacing: Tokens.spacing.small

                    TextButton {
                        text: qsTr("Allow")
                        type: TextButton.Filled
                        onClicked: Ai.approveCommand(messageItem.message)
                    }

                    TextButton {
                        text: qsTr("Deny")
                        type: TextButton.Tonal
                        onClicked: Ai.rejectCommand(messageItem.message)
                    }
                }
            }

            // Thinking indicator (animated dots)
            Row {
                id: thinkingDots
                anchors.centerIn: parent
                visible: messageContent.length === 0 && messageThinking && !messageDone
                spacing: 6

                Repeater {
                    model: 3

                    Rectangle {
                        width: 8
                        height: 8
                        radius: 4
                        color: isUser
                            ? Colours.palette.m3onPrimaryContainer
                            : Colours.palette.m3onSurfaceVariant

                        // Smooth wave animation
                        SequentialAnimation on scale {
                            running: messageContent.length === 0 && messageThinking && !messageDone
                            loops: Animation.Infinite

                            PauseAnimation { duration: index * 200 }
                            NumberAnimation {
                                from: 1.0
                                to: 1.4
                                duration: 500
                                easing.type: Easing.InOutQuad
                            }
                            NumberAnimation {
                                from: 1.4
                                to: 1.0
                                duration: 500
                                easing.type: Easing.InOutQuad
                            }
                            PauseAnimation { duration: (2 - index) * 200 }
                        }

                        SequentialAnimation on opacity {
                            running: messageContent.length === 0 && messageThinking && !messageDone
                            loops: Animation.Infinite

                            PauseAnimation { duration: index * 200 }
                            NumberAnimation {
                                from: 0.4
                                to: 1.0
                                duration: 500
                                easing.type: Easing.InOutQuad
                            }
                            NumberAnimation {
                                from: 1.0
                                to: 0.4
                                duration: 500
                                easing.type: Easing.InOutQuad
                            }
                            PauseAnimation { duration: (2 - index) * 200 }
                        }
                    }
                }
            }
        }
    }
}
