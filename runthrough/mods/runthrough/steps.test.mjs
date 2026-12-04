// node --test
import { test } from "node:test";
import assert from "node:assert/strict";
import { pending, next, answered, herdrList, partOf, header, deck } from "./steps.js";

const none = () => undefined;
// Herdr's agents() rows, as AgentInfo gives them (seq: higher changed more recently).
const agent = (address, status, seq, tab = "tb1") => ({ address, status, seq, tab, space_name: "web", tab_name: `zz-test-${address}` });
const herdrAgents = [agent("t5", "blocked", 30), agent("t6", "working", 10), agent("t7", "done", 20), agent("t8", "idle", 5),
  agent("laptop/t9", "blocked", 40), agent("t10", "blocked", 1, "settled-tab")];
const status = (t) => herdrAgents.find((a) => a.address === t)?.status;

test("herdrList: blocked panes only, not settled, oldest first; a finished one waits on nobody", () => {
  const l = herdrList(herdrAgents, new Set(["settled-tab"]));
  assert.equal(l.source, "herdr");
  assert.equal(l.known, true);
  assert.deepEqual(l.rows.map((r) => r.terminal), ["t5", "laptop/t9"]);
  assert.deepEqual(l.rows[0], { terminal: "t5", space: "web", tab: "zz-test-t5", status: "blocked", wants: "Herdr says it needs you.", badge: null });
});

test("herdrList: not known while a machine's layout is still loading, or with no agents listed", () => {
  assert.equal(herdrList(herdrAgents, new Set(), false).known, false);
  assert.equal(herdrList([], new Set(), true).known, false);
});

test("next: the oldest first with how many are left, then 'turns'; Herdr listing no agents yet is 'unknown'", () => {
  const l = herdrList(herdrAgents);
  assert.deepEqual(next(l, [], status).row.terminal, "t10");
  assert.equal(next(l, [], status).left, 2);
  assert.deepEqual(next(l, ["t10", "t5", "laptop/t9"], status), { end: "turns" });
  assert.deepEqual(next(herdrList([]), [], none), { end: "unknown" });
  assert.deepEqual(next(herdrList([agent("t8", "idle", 5)]), [], none), { end: "turns" });
});

test("pending: a row goes once answered elsewhere: gone, working, or no longer blocked", () => {
  const l = herdrList(herdrAgents, new Set(["settled-tab"]));
  assert.deepEqual(pending(l, [], (t) => ({ t5: "idle", "laptop/t9": "blocked" })[t]).map((r) => r.terminal), ["laptop/t9"]);
  assert.deepEqual(pending(l, [], none), []);
  assert.deepEqual(pending(l, [], () => "working"), []);
});

test("partOf and header: the place in the run", () => {
  const l = herdrList(herdrAgents, new Set(["settled-tab"]));
  assert.deepEqual(partOf(l, ["t5"], status, "t5"), { label: "Asking", n: 1, of: 2 });
  assert.deepEqual(partOf(l, ["t5"], (t) => (t === "laptop/t9" ? "idle" : status(t)), "t5"), { label: "Asking", n: 1, of: 1 });
  assert.deepEqual(header(l, ["t5", "laptop/t9"], status, "laptop/t9"), { badge: "ASKING", count: "2 of 2", herdr: true });
  assert.equal(partOf(l, ["t7"], status, "t7"), null);
});

test("answered: working, gone, or a blocked pane unblocked; still blocked is not", () => {
  assert.equal(answered("blocked", "working"), true);
  assert.equal(answered("blocked", "done"), true);
  assert.equal(answered("blocked", "idle"), true);
  assert.equal(answered("blocked", undefined), true);
  assert.equal(answered("blocked", "blocked"), false);
});

test("deck: the run's size on the top card", () => {
  assert.equal(deck(herdrList(herdrAgents, new Set(["settled-tab"])), status), "2 asking");
});
