// Run with node --test tests/launcher.cjs. No session, network, or clipboard required.
const {test} = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");

function load(name) {
    const scope = {};
    const file = __dirname + "/../modules/launcher/services/" + name + ".js";
    vm.runInNewContext(fs.readFileSync(file, "utf8"), scope, {filename: file});
    return scope;
}
const menu = load("MenuModel");
const clip = load("ClipboardModel");
const picker = load("PickerLayout");

const defaults = menu.parseJsonc(fs.readFileSync(__dirname + "/../assets/menu/menu.jsonc", "utf8"));
const options = {dangerous: false, clipboard: true};

test("apps submenu passes the query through and keeps original entries", () => {
    const app = {name: "Zen", genericName: "Browser"};
    const tree = menu.mergeTrees(defaults, {apps: {label: "Programs"}});
    const routes = menu.buildMenu(tree, {}, options);
    const search = query => query === "zen" ? [app] : [];
    assert.equal(routes.apps.breadcrumb, "Programs");
    assert.equal(menu.rowsFor(routes, "apps", " Zen ", search)[0].entry, app);
    assert.equal(menu.rowsFor(routes, "", "zen", search)[0].desc, "Browser");
    assert.equal(menu.rowsFor(routes, "apps", "missing", search).length, 0);
});

test("hidden parents prune descendants from browsing, search and direct routes", () => {
    const guard = defaults["trigger.capture.screenrecord"].when;
    const hidden = menu.buildMenu(defaults, {}, options);
    const route = "trigger.capture.screenrecord";
    assert.equal(menu.rowsFor(hidden, "", "fullscreen", () => []).length, 0);
    assert.equal(menu.rowsFor(hidden, route, "").length, 0);
    const visible = menu.buildMenu(defaults, {[guard]: true}, options);
    assert.equal(menu.rowsFor(visible, "trigger", "fullscreen").length, 2);
    const tree = menu.mergeTrees(defaults, {trigger: {enabled: false}});
    assert.equal(menu.buildMenu(tree, {[guard]: true}, options)[route], undefined);
});

test("power commands and clipboard follow launcher settings even under custom IDs", () => {
    const tree = menu.mergeTrees(defaults, {"system.extra": {internal: "clipboard", label: "History"}});
    const hidden = menu.buildMenu(tree, {}, {...options, clipboard: false});
    const visible = menu.buildMenu(tree, {}, {...options, dangerous: true});
    for (const name of ["logout", "shutdown", "reboot", "clipboard"]) {
        assert.equal(menu.allowed(name, {dangerous: false, clipboard: false}), false);
        assert.equal(hidden.system.rows.some(row => row.internal === name), false);
        assert.equal(visible.system.rows.some(row => row.internal === name), true);
    }
    assert.equal(menu.rowsFor(hidden, "system", "reboot").length, 0);
});

test("disabled rows stay disabled during search and block access to their children", () => {
    const tree = menu.mergeTrees(defaults, {
        "system.lock": {disabled: "busy"},
        "trigger.capture": {disabled: "busy"}
    });
    const routes = menu.buildMenu(tree, {busy: true}, options);
    assert.equal(menu.rowsFor(routes, "system", "lock")[0].disabled, true);
    assert.equal(routes["trigger.capture"], undefined);
    assert.equal(menu.rowsFor(routes, "trigger", "capture")[0].disabled, true);
});

test("pins stay first, newest visible clipboard entry gets focus", () => {
    const history = ["5\tnew text", "4\t[[ binary data 8 KiB png 4x4 ]]", "3\tpin"].map((line,i) => clip.parse(line,i,["3"]));
    const rows = clip.visibleItems(history, "all", "");
    assert.equal(rows[0].id, "3");
    assert.equal(rows[clip.newestIndex(rows)].id, "5");
    assert.equal(history[0].id, "5");
    assert.equal(clip.visibleItems(history, "images", "")[0].mime, "image/png");
    assert.equal(clip.visibleItems(history, "misc", "NEW").length, 1);
    assert.equal(clip.newestIndex(clip.visibleItems(history, "all", "missing")), -1);
    assert.equal(clip.deletable(history, "all").map(i=>i.id).join(), "5,4");
    assert.equal(clip.deletable(history, "images").map(i=>i.id).join(), "4");
});
test("remote preview needs consent and only accepts web links", () => {
    for (const url of ["file:///tmp/image.png","data:image/png,xyz","javascript:noop","https://a b"])
        assert.equal(clip.remoteImage(url), false);
    assert.equal(clip.remoteImage("https://example.org/x.png"), true);
    assert.equal(clip.parse("1\thttps://example.org/x.png",0,[]).hasImageUrl,true);
});
test("empty picker results have no header or spacer rows", () => {
    assert.equal(picker.layout([{title:"No results",items:[]}], 4).rows.length,0);
    const grid = picker.layout([{id:"first",title:"Group",items:[1,2,3]}],2);
    assert.equal(grid.rowOf.join(), "1,1,2");
    assert.equal(grid.flat.length,3);
});

test("route preflight accepts only possible submenus and refresh checks current guards", () => {
    const tree = {
        apps: {provider: "apps"},
        hidden: {enabled: false},
        "hidden.child": {provider: "apps"},
        empty: {},
        tools: {when: "available"},
        "tools.capture": {disabled: "busy"},
        "tools.capture.run": {action: "capture"}
    };
    const possible = menu.buildMenu(tree, null, options);
    for (const id of ["unknown", "hidden", "hidden.child", "empty", "tools.capture.run", "constructor"])
        assert.equal(possible[id], undefined);
    assert.ok(possible.apps);
    assert.ok(possible["tools.capture"]);
    assert.equal(menu.buildMenu(tree, {}, options)["tools.capture"], undefined);
    assert.ok(menu.buildMenu(tree, {available: true}, options)["tools.capture"]);
    assert.equal(menu.buildMenu(tree, {available: true, busy: true}, options)["tools.capture"], undefined);
});

test("capture actions use CLI 2 and stopping cannot start a recording", () => {
    const action = id => defaults["trigger.capture." + id].action;
    assert.equal(action("screenshot"), "caelestia screenshot region -e");
    assert.equal(action("screenrecord.stop"), "caelestia record stop");
    for (const [id, target] of [["fullscreen", "screen"], ["region", "region"]]) {
        assert.equal(action("screenrecord." + id), "caelestia record start " + target);
        assert.equal(action("screenrecord." + id + "-sound"), "caelestia record start " + target + " -s");
    }
});

test("a rejected open cancels an earlier request waiting on guards", () => {
    // Run the actual IPC functions with guard completion deliberately held back.
    const source = fs.readFileSync(__dirname + "/../daemons/Shortcuts.qml", "utf8");
    const root = {menuRequest: 0};
    const menuTimeout = {start() { this.running = true; }, stop() { this.running = false; }};
    const scope = {
        root, menuTimeout,
        GlobalConfig: {launcher: {enabled: true, menu: {enabled: true}}},
        ShellState: {forActive: () => ({navigation: {menuAvailable: true}})},
        MenuService: {canRequestRoute: route => route === "setup", evalConds() {}}
    };
    for (const name of ["cancelMenuRequest", "open", "openResult"]) {
        const fn = source.match(new RegExp("^([ ]*)function " + name + "\\([^)]*\\)[^{]*\\{[\\s\\S]*?^\\1\\}", "m"))[0];
        root[name] = vm.runInNewContext("(" + fn.replace(/: (string|void)\b/g, "") + ")", scope);
    }
    assert.equal(root.open("setup"), "pending:1");
    assert.equal(root.open("unknown"), "disabled");
    assert.equal(root.openResult("1"), "cancelled");
    assert.equal(root.menuScreen, null);
    assert.equal(menuTimeout.running, false);
});
