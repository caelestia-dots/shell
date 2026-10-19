#!/usr/bin/env node
// Checks that Ai.dropFrom() always terminates. A negative index used to spin
// forever (removeMessage ignores it, so the length never changes) and that
// froze the whole shell: the QML event loop never got control back.
// Runs the real functions, lifted straight out of services/Ai.qml.

const assert = require("assert");
const src = require("fs").readFileSync(__dirname + "/../services/Ai.qml", "utf8");

const lift = name => {
    const start = src.indexOf(`    function ${name}(`);
    assert.notStrictEqual(start, -1, `${name}() not found in Ai.qml`);
    const end = src.indexOf("\n    }\n", start);
    const body = src.slice(src.indexOf("{", start) + 1, end);
    // QML resolves bare ids (messageIDs) against the component scope; `with` mimics that.
    return new Function("root", "index", `with (root) { ${body} }`);
};

const removeMessage = lift("removeMessage");
const dropFrom = lift("dropFrom");

const makeRoot = n => ({
    awaiting: true,
    messageIDs: Array.from({length: n}, (_, i) => i),
    messageByID: Object.fromEntries(Array.from({length: n}, (_, i) => [i, {}])),
    // a runaway loop would otherwise hang this script the way it hung the shell
    removeMessage(i) {
        assert.ok(++this.calls <= n + 10, "dropFrom() never terminated");
        removeMessage(this, i);
    },
    calls: 0,
    messagesChanged() {},
    saveChat() {}
});

// the freeze: anything below zero must be a no-op, not an endless loop
for (const bad of [-1, -5]) {
    const root = makeRoot(3);
    dropFrom(root, bad);
    assert.strictEqual(root.messageIDs.length, 3, `dropFrom(${bad}) must not drop anything`);
}

// and it still truncates properly
const root = makeRoot(5);
dropFrom(root, 2);
assert.deepStrictEqual(root.messageIDs, [0, 1]);
assert.strictEqual(root.awaiting, false);

const all = makeRoot(4);
dropFrom(all, 0);
assert.deepStrictEqual(all.messageIDs, []);

console.log("ok: dropFrom terminates for negative, partial and full drops");
