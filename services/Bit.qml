pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Caelestia.Services
import Caelestia.I18n
import qs.utils

// Bit's state (mirrors the agents) and the user's choices for it: outfit, desktop Bit, sounds.
Singleton {
    id: root

    readonly property string name: "Coco"

    // "auto" = seasonal outfit, "none" = bare, otherwise an outfit id
    property string outfitPref: "auto"
    // Theme palette role for the body: "primary", "secondary", "tertiary" or "primaryContainer"
    property string colorPref: "primary"
    property bool desktop: false
    property bool sounds: true
    property bool walk: true
    property bool talk: true
    property bool remind: true
    // Manual focus mode: Coco quiet, approval card held back, notifications on Do Not Disturb
    property bool prWatch: false
    property bool deployWatch: false
    property bool focusMode: false
    property bool dndBefore: false
    property int xp: 0
    property string lastRecap: ""
    property real deskX: -1
    property real deskY: -1
    property string deskScreen: ""
    readonly property string homeScreen: Screens.screens.some(s => s.name === deskScreen) ? deskScreen : (Screens.screens[0]?.name ?? "")
    property real spotX: -1
    property real spotY: -1
    property bool loaded: false

    readonly property var sessions: AgentSessions.sessions
    readonly property var lead: sessions.find(x => x.state === "waiting") ?? sessions.find(x => x.state === "error") ?? sessions.find(x => x.state === "working")
    readonly property string tool: lead?.tool ?? ""
    readonly property string mood: sessions.some(x => x.state === "waiting") ? "waiting" : sessions.some(x => x.state === "error") ? "error" : sessions.some(x => x.state === "working") ? "working" : sessions.length > 0 ? "idle" : "sleep"
    readonly property bool dancing: Players.active?.isPlaying ?? false
    // ponytail: keyword guess from title/artist/album, MPRIS has no tempo or genre
    readonly property string musicVibe: {
        const p = Players.active;
        const t = `${p?.trackTitle ?? ""} ${p?.trackArtist ?? ""} ${p?.trackAlbum ?? ""}`.toLowerCase();
        if (/lo-?fi|chill|ambient|sleep|rain|piano|acoustic|calm|relax|study|jazz/.test(t))
            return "calm";
        if (/remix|dance|edm|party|metal|punk|rock|techno|house|trap|bass|hype|workout/.test(t))
            return "hype";
        return "normal";
    }
    readonly property bool tired: ClaudeUsage.enabled && Math.max(ClaudeUsage.sessionUtilization, ClaudeUsage.weeklyUtilization) >= 0.95
    readonly property bool night: Time.hours >= 23 || Time.hours < 6
    readonly property bool lowBattery: UPower.displayDevice.isLaptopBattery && UPower.onBattery && UPower.displayDevice.percentage <= 0.2
    property int hotTicks: 0
    readonly property bool worried: lowBattery || hotTicks >= 3
    readonly property bool alarmed: mood === "waiting" || mood === "error"
    readonly property string colorRole: colorPref.charAt(0).toUpperCase() + colorPref.slice(1)
    readonly property color body: alarmed ? Colours.palette.m3errorContainer : Colours.palette[`m3${colorPref}`]
    readonly property color eye: alarmed ? Colours.palette.m3onErrorContainer : Colours.palette[`m3on${colorRole}`]
    readonly property color accent: Colours.palette.m3error

    readonly property string seasonal: {
        const d = new Date();
        const md = (d.getMonth() + 1) * 100 + d.getDate();
        if (md >= 1020 && md <= 1101)
            return "pumpkin";
        if (md >= 1215 && md <= 1226)
            return "santa";
        if (md >= 1231 || md <= 102)
            return "party";
        return "";
    }
    readonly property string outfit: outfitPref === "auto" ? seasonal : outfitPref === "none" ? "" : outfitPref

    // Bond: xp from focus sessions, finished agent runs and cleared todos; each level unlocks outfits
    readonly property int level: Math.floor(Math.sqrt(xp / 25)) + 1
    readonly property real levelProgress: (xp - 25 * (level - 1) * (level - 1)) / (25 * level * level - 25 * (level - 1) * (level - 1))
    readonly property var outfitLevels: ({
            cap: 2,
            bow: 2,
            shades: 2,
            catears: 3,
            flower: 3,
            headphones: 4,
            tophat: 4,
            wizard: 5,
            halo: 5,
            crown: 6
        })

    function unlockLevel(id: string): int {
        return outfitLevels[id] ?? 1;
    }

    function addXp(n: int): void {
        if (!loaded)
            return;
        const before = level;
        xp += n;
        save();
        if (level > before) {
            play("done");
            reacted(Tr.tr("Level %1! New things to wear.").arg(level), true);
        }
    }

    property string prevMood: mood
    readonly property int pending: AgentSessions.approvals.length
    property int prevPending: 0

    readonly property bool fullscreen: Hypr.focusedWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false
    readonly property bool focusing: focusMode || (Pomodoro.running && Pomodoro.focus)
    readonly property bool quiet: focusing || fullscreen || GameMode.enabled

    // Shown above the desktop Coco; `cheer` also makes it hop
    signal reacted(string text, bool cheer)

    property bool askOpen: false
    property string lastHabitNudge: ""
    property string lastBriefing: ""
    property double lastMusicCheer: 0
    property var seenNotifs: []

    property int prevTodosLeft: 0
    property int prevTodosDone: 0
    property double lastTodoReward: 0

    // Coco says it if it can; false means the caller should fall back to a plain notification
    // `prompt`: if set, clicking the bubble sends it to the chat so Coco can help with it
    property string suggestion: ""

    function announce(text: string, prompt = ""): bool {
        if (!desktop || !talk || quiet)
            return false;
        play("ask");
        reacted(prompt ? `${text}\n${Tr.tr("Tap for help")}` : text, false);
        suggestion = prompt;
        return true;
    }

    function play(name: string): void {
        if (sounds)
            Quickshell.execDetached(["sh", "-c", 'f=$(ls "$1/$3".* 2>/dev/null | head -n1); pw-play --volume=0.6 "${f:-$2}"', "_", `${Paths.data}/sounds`, Quickshell.shellPath(`assets/sounds/${name}.wav`), name]);
    }

    function save(): void {
        saveTimer.restart();
    }

    function setOutfit(id: string): void {
        if (unlockLevel(id) > level)
            return;
        outfitPref = id;
        save();
    }

    function setPrWatch(on: bool): void {
        prWatch = on;
        prSeen = null;
        save();
    }

    // Tells you when CI on one of your open PRs fails or passes, or a review lands.
    // First poll after enabling only records the current state.
    property var prSeen: null

    function checkPrs(raw: string): void {
        let nodes;
        try {
            nodes = JSON.parse(raw).data.viewer.pullRequests.nodes;
        } catch (e) {
            return;
        }
        const seen = {};
        for (const pr of nodes) {
            const now = {
                ci: pr.commits.nodes[0]?.commit.statusCheckRollup?.state ?? "",
                review: pr.reviewDecision ?? ""
            };
            const old = prSeen?.[pr.url];
            seen[pr.url] = now;
            if (!old)
                continue;
            const name = `${pr.repository.nameWithOwner} #${pr.number}`;
            let text = "";
            if (now.ci !== old.ci && (now.ci === "FAILURE" || now.ci === "ERROR"))
                text = Tr.tr("CI failed on %1").arg(name);
            else if (now.ci !== old.ci && now.ci === "SUCCESS")
                text = Tr.tr("CI passed on %1").arg(name);
            else if (now.review !== old.review && now.review === "APPROVED")
                text = Tr.tr("%1 was approved").arg(name);
            else if (now.review !== old.review && now.review === "CHANGES_REQUESTED")
                text = Tr.tr("Changes requested on %1").arg(name);
            if (text && !announce(text))
                Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "Pull request", text]);
        }
        prSeen = seen;
    }

    function setDeployWatch(on: bool): void {
        deployWatch = on;
        deploySeen = null;
        save();
    }

    // Tells you when a Vercel deployment finishes or fails. First poll after enabling only records the current state.
    property var deploySeen: null
    property real deployFetched: 0

    function checkDeploys(): void {
        const res = Integrations.results.vercel;
        if (!deployWatch || !res?.rows || res.fetched === deployFetched)
            return;
        deployFetched = res.fetched;
        if (deploySeen) {
            for (const r of res.rows) {
                if (deploySeen.includes(r.id) || (r.state !== "READY" && r.state !== "ERROR"))
                    continue;
                const text = r.state === "READY" ? Tr.tr("Vercel deployed %1").arg(r.title) : Tr.tr("Vercel deploy failed: %1").arg(r.title);
                if (!announce(text))
                    Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "Deployment", text]);
            }
        }
        deploySeen = res.rows.map(r => r.id);
    }

    Connections {
        target: Integrations

        function onResultsChanged(): void {
            root.checkDeploys();
        }
    }

    Timer {
        interval: 5 * 60 * 1000
        running: root.deployWatch && root.loaded && Integrations.keyringLoaded && Integrations.configured("vercel")
        repeat: true
        triggeredOnStart: true
        onTriggered: Integrations.refresh("vercel")
    }

    Timer {
        interval: 5 * 60 * 1000
        running: root.prWatch && root.loaded
        repeat: true
        triggeredOnStart: true
        onTriggered: prProc.running = true
    }

    Process {
        id: prProc

        command: ["gh", "api", "graphql", "-f", "query={viewer{pullRequests(first:20,states:OPEN){nodes{number url repository{nameWithOwner} reviewDecision commits(last:1){nodes{commit{statusCheckRollup{state}}}}}}}}"]
        stdout: StdioCollector {
            onStreamFinished: root.checkPrs(text)
        }
    }

    function setColor(id: string): void {
        colorPref = id;
        save();
    }

    function setDesktop(on: bool): void {
        desktop = on;
        save();
    }

    function setWalk(on: bool): void {
        walk = on;
        save();
    }

    function setTalk(on: bool): void {
        talk = on;
        save();
    }

    function setRemind(on: bool): void {
        remind = on;
        save();
    }

    function setFocusMode(on: bool): void {
        if (on === focusMode)
            return;
        if (on) {
            dndBefore = Notifs.dnd;
            Notifs.dnd = true;
        } else {
            Notifs.dnd = dndBefore;
        }
        focusMode = on;
        play(on ? "focus-start" : "focus-end");
        save();
    }

    function setSounds(on: bool): void {
        sounds = on;
        save();
    }

    // Park Coco on a screen; x resets to the default spot, y is kept (pass -1 for the default spot).
    function toScreen(name: string, y: real): void {
        if (name === homeScreen || !Screens.screens.some(s => s.name === name))
            return;
        deskScreen = name;
        deskX = -1;
        deskY = y;
        save();
    }

    // Hop Coco to the next screen, for dropping it at a screen edge.
    function nextScreen(y: real): void {
        const names = Screens.screens.map(s => s.name);
        if (names.length > 1)
            toScreen(names[(Math.max(0, names.indexOf(homeScreen)) + 1) % names.length], y);
    }

    // `caelestia shell bit here` / `bit next`, for a keybind or when Coco is hidden behind windows
    IpcHandler {
        function here(): void {
            root.toScreen(Hypr.focusedMonitor?.name ?? "", -1);
        }

        function next(): void {
            root.nextScreen(root.spotY);
        }

        function screen(): string {
            return root.homeScreen;
        }

        target: "bit"
    }

    function moveDesktop(x: real, y: real): void {
        deskX = x;
        deskY = y;
        save();
    }

    // Approve or refuse the oldest plain permission request from the keyboard (questions are answered on the card)
    function decideFirst(decision: string): void {
        const a = AgentSessions.approvals.find(x => x.questions.length === 0);
        if (a)
            AgentSessions.decide(a.id, decision, {});
    }

    function jumpToWaiting(): void {
        const s = sessions.find(x => x.state === "waiting") ?? sessions[0];
        if (s)
            AgentSessions.focusTerminal(s.pid);
    }

    onMoodChanged: {
        if (mood === "error")
            play("oops");
        else if (mood === "idle" && (prevMood === "working" || prevMood === "waiting")) {
            play("done");
            addXp(5);
        }
        prevMood = mood;
    }

    onLowBatteryChanged: {
        if (!lowBattery)
            return;
        play("oops");
        Quickshell.execDetached(["notify-send", "-a", "caelestia-shell", "-u", "critical", "-i", "battery-caution", "Battery low", `${Math.round(UPower.displayDevice.percentage * 100)}% left, plug in a charger.`]);
    }

    onPendingChanged: {
        if (pending > prevPending)
            play("ask");
        prevPending = pending;
    }

    // Coco's answer to a quick question, shown even in quiet mode because the user asked for it
    signal replied(string text)
    property bool askPending: false

    function ask(text: string): void {
        const q = text.trim();
        if (!q || askPending)
            return;
        askPending = true;
        askTimeout.restart();
        replied(Tr.tr("Hmm, let me think..."));
        Ai.sendUserMessage(q);
    }

    Timer {
        id: askTimeout

        interval: 90000
        onTriggered: {
            if (root.askPending)
                root.replied(Tr.tr("I have no answer for that."));
            root.askPending = false;
        }
    }

    Connections {
        target: Ai

        function onResponseFinished(): void {
            if (!root.askPending)
                return;
            const msg = Ai.messageByID[[...Ai.messageIDs].reverse().find(i => Ai.messageByID[i]?.role === "assistant")];
            // a tool-call turn or an empty reply means the real answer is still coming
            if (!msg || msg.functionCall || !msg.content.trim())
                return;
            root.askPending = false;
            askTimeout.stop();
            const text = msg.content.replace(/[*_`#>]/g, "").replace(/\s+/g, " ").trim();
            root.replied(text.length > 260 ? `${text.slice(0, 260)}...\n${Tr.tr("Tap to read the rest")}` : text || Tr.tr("I have no answer for that."));
        }

        function onAwaitingChanged(): void {
            if (root.askPending && Ai.awaiting) {
                root.askPending = false;
                askTimeout.stop();
                root.replied(Tr.tr("That needs your OK, open the chat to allow it."));
            }
        }

        function onFailed(): void {
            if (root.askPending) {
                root.askPending = false;
                askTimeout.stop();
                root.replied(Tr.tr("Sorry, that didn't work."));
            }
        }
    }

    // only a todo ticked off counts (deleting the last one does not), and at most one bonus per 10 minutes so tick/untick can't be farmed
    Connections {
        target: Todos

        function onItemsChanged(): void {
            const done = Todos.items.filter(i => i.done).length;
            const left = Todos.items.length - done;
            const finished = done > root.prevTodosDone;
            root.prevTodosDone = done;
            if (finished && left === 0 && root.prevTodosLeft > 0 && Date.now() - root.lastTodoReward > 600000) {
                root.lastTodoReward = Date.now();
                root.addXp(10);
                if (!root.quiet)
                    root.reacted(Tr.tr("All tasks done, well done!"), true);
            }
            root.prevTodosLeft = left;
        }
    }

    property int prevSessions: 0

    Connections {
        target: Pomodoro

        function onSessionsTodayChanged(): void {
            if (Pomodoro.loaded && Pomodoro.sessionsToday > root.prevSessions)
                root.addXp(20);
            root.prevSessions = Pomodoro.sessionsToday;
        }
    }

    onDancingChanged: {
        // players flip play/pause often, so cheer at most once every two minutes
        if (dancing && !quiet && Date.now() - lastMusicCheer > 120000) {
            lastMusicCheer = Date.now();
            reacted(musicVibe === "calm" ? Tr.tr("Mmm, cosy tunes") : musicVibe === "hype" ? Tr.tr("Ooh, bangers!") : Tr.tr("Ooh, music!"), true);
        }
    }

    // a drop must last 4s so brief reconnects stay quiet
    Connections {
        target: Nmcli

        function onIsConnectedChanged(): void {
            if (!Nmcli.isConnected)
                dropWifi.restart();
            else
                dropWifi.stop();
        }
    }

    Timer {
        id: dropWifi

        interval: 4000
        onTriggered: if (!Nmcli.isConnected && !root.quiet)
            root.reacted(Tr.tr("The network dropped."), false)
    }

    Connections {
        target: VPN

        function onConnectedChanged(): void {
            if (VPN.connected)
                dropVpn.stop();
            else
                dropVpn.restart();
        }
    }

    Timer {
        id: dropVpn

        interval: 4000
        onTriggered: if (!VPN.connected && !VPN.disconnecting && !root.quiet)
            root.reacted(Tr.tr("VPN disconnected."), false)
    }

    // ponytail: matches the notification text, so it only catches downloads that announce themselves
    Connections {
        target: Notifs

        function onListChanged(): void {
            const n = Notifs.list[0];
            // removing a notification reshuffles the list, so only react to ones not seen before
            if (!n || root.seenNotifs.includes(n))
                return;
            root.seenNotifs = [n, ...root.seenNotifs].slice(0, 50);
            if (!Notifs.loaded || !root.desktop || root.quiet)
                return;
            if (/download/i.test(n.summary) && /complete|finish|done/i.test(`${n.summary} ${n.body}`))
                root.reacted(Tr.tr("Your download is finished!"), true);
            else if (/telegram|discord|whatsapp|signal|element|slack|fractal|thunderbird|geary|kdeconnect|messag/i.test(n.appName) && n.body.length > 0)
                root.announce(Tr.tr("%1 sent a message.").arg(n.summary || n.appName), `Draft a short, friendly reply to this message and give two options.\n\nFrom: ${n.summary}\n${n.body}`);
            else if (n.body.length > 200)
                root.announce(Tr.tr("Long message from %1.").arg(n.appName || n.summary), `Summarize this notification in two lines.\n\n${n.summary}\n${n.body}`);
        }
    }

    Timer {
        interval: 60 * 1000
        running: root.desktop && root.remind && root.loaded
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const today = Habits.isoDate(new Date());
            if (Time.hours >= 5 && Time.hours < 12 && root.lastBriefing !== today && root.announce(Tr.tr("Good morning! Want your briefing for today?"), "/briefing")) {
                root.lastBriefing = today;
                root.save();
            } else if (Time.hours >= 5 && root.lastBriefing === today && root.lastRecap !== today && new Date().getDay() === 1) {
                const w = AgentSessions.recap(7);
                if (w.sessions === 0) {
                    root.lastRecap = today;
                } else if (root.announce(Tr.tr("New week! Want last week's coding recap?"), root.recapPrompt(w))) {
                    root.lastRecap = today;
                    root.save();
                }
            }
        }
    }

    function recapPrompt(w: var): string {
        return `Sum up my last week of coding-agent work in three short lines and point out what stood out.\n\nSessions: ${w.sessions}\nFiles touched: ${w.files}\nLines: +${w.add} -${w.del}\nCommands run: ${w.commands}\nPermissions answered: ${w.permissions}\nTop agent: ${w.topAgent || "none"}\nTop project: ${w.topProject || "none"}\nBusiest day: ${w.busiestDay || "none"}\nLongest session: ${Math.round(w.longest / 60000)} min`;
    }

    Timer {
        interval: 15 * 60 * 1000
        running: root.desktop && root.remind && Habits.loaded
        repeat: true
        onTriggered: {
            const today = Habits.isoDate(new Date());
            if (Time.hours < 19 || root.lastHabitNudge === today)
                return;
            const left = Habits.habits.filter(h => !Habits.isDone(h.id, today));
            if (left.length > 0 && root.announce(left.length === 1 ? Tr.tr("Still to do today: %1").arg(left[0].text) : Tr.tr("%1 habits still to do today.").arg(left.length)))
                root.lastHabitNudge = today;
        }
    }

    ServiceRef {
        service: root.desktop ? Cpu : null
    }

    // ponytail: three 5s samples above 90% = "high CPU"; no smoothing beyond that
    Timer {
        interval: 5000
        running: root.desktop
        repeat: true
        onTriggered: root.hotTicks = Cpu.percentage > 0.9 ? root.hotTicks + 1 : 0
    }

    Timer {
        id: saveTimer

        interval: 500
        onTriggered: {
            if (root.loaded)
                file.setText(JSON.stringify({
                    outfit: root.outfitPref,
                    color: root.colorPref,
                    prWatch: root.prWatch,
                    deployWatch: root.deployWatch,
                    xp: root.xp,
                    lastRecap: root.lastRecap,
                    desktop: root.desktop,
                    sounds: root.sounds,
                    walk: root.walk,
                    talk: root.talk,
                    remind: root.remind,
                    focusMode: root.focusMode,
                    dndBefore: root.dndBefore,
                    lastBriefing: root.lastBriefing,
                    deskX: root.deskX,
                    deskY: root.deskY,
                    deskScreen: root.deskScreen
                }));
        }
    }

    FileView {
        id: file

        printErrors: false
        path: `${Paths.data}/bit.json`
        onLoaded: {
            try {
                const d = JSON.parse(text());
                root.outfitPref = String(d.outfit ?? "auto");
                root.colorPref = String(d.color ?? "primary");
                root.prWatch = !!d.prWatch;
                root.deployWatch = !!d.deployWatch;
                root.xp = Number(d.xp ?? 0);
                root.lastRecap = String(d.lastRecap ?? "");
                root.desktop = !!d.desktop;
                root.sounds = d.sounds !== false;
                root.walk = d.walk !== false;
                root.talk = d.talk !== false;
                root.remind = d.remind !== false;
                root.focusMode = !!d.focusMode;
                root.dndBefore = !!d.dndBefore;
                root.lastBriefing = String(d.lastBriefing ?? "");
                root.deskX = Number(d.deskX ?? -1);
                root.deskY = Number(d.deskY ?? -1);
                root.deskScreen = String(d.deskScreen ?? "");
            } catch (e) {
                console.warn("bit.json unreadable, using defaults");
            }
            root.loaded = true;
        }
        onLoadFailed: root.loaded = true
    }
}
