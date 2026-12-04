import { test } from "node:test";
import assert from "node:assert/strict";
import { accounts, row, short, windowText, why, STALE_S } from "./rows.js";

const hhmm = (s) => { const d = new Date(s * 1000); return `${d.getUTCHours()}:${String(d.getUTCMinutes()).padStart(2, "0")}`; };

test("accounts: the index's rows, nothing from a bad or missing index, no paths out of the folder", () => {
  assert.deepEqual(accounts('[{"label":"claude","file":"ab12cd34.json"},{"label":"work","file":"../x.json"},{"file":"y.json"}]'),
    [{ label: "claude", file: "ab12cd34.json" }]);
  assert.deepEqual(accounts(null), []);
  assert.deepEqual(accounts("{not json"), []);
  assert.deepEqual(accounts('{"label":"x"}'), []);
});

test("row: figures and why the last refresh failed", () => {
  const r = row("work", JSON.stringify({ fetched_at: 100, usage: { five_hour: {} }, error: "rate-limited", error_at: 200, backoff_until: 900 }));
  assert.deepEqual(r, { name: "work", usage: { five_hour: {} }, at: 100, error: "rate-limited", errorAt: 200, retry: 900 });
  assert.deepEqual(row("x", "{half"), { name: "x", usage: null, at: null, error: null, errorAt: null, retry: null });
});

test("short", () => {
  assert.equal(short(30), "1m");
  assert.equal(short(125), "2m");
  assert.equal(short(3 * 3600 + 600), "3h");
  assert.equal(short(2 * 86400 + 4 * 3600), "2d");
});

test("windowText: rounded, coloured by what is shown, and the time to reset", () => {
  const now = Date.parse("2030-01-01T09:00:00Z") / 1000;
  assert.deepEqual(windowText({ utilization: 99.6, resets_at: "2030-01-01T09:59:00Z" }, now), { pct: "100%", level: "full", reset: "↻59m" });
  assert.deepEqual(windowText({ utilization: 80 }, now), { pct: "80%", level: "near", reset: "" });
  assert.deepEqual(windowText({ utilization: 12.4, resets_at: "2030-01-03T09:00:00Z" }, now), { pct: "12%", level: "low", reset: "↻2d" });
  assert.deepEqual(windowText(null, now), { pct: "—", level: null, reset: "" });
});

test("why: only for stale or missing figures with a recorded failure", () => {
  const now = 10000;
  assert.equal(why({ at: now - 60, usage: {}, error: "offline?" }, now, hhmm), null);
  assert.equal(why({ at: now - STALE_S - 1, usage: {}, error: "offline?" }, now, hhmm), "offline?");
  assert.equal(why({ at: null, usage: null, error: "not signed in" }, now, hhmm), "not signed in");
  assert.equal(why({ at: now - STALE_S - 1, usage: {}, error: "rate-limited", retry: 12600 }, now, hhmm), "rate-limited · retry 3:30");
  assert.equal(why({ at: now - STALE_S - 1, usage: {}, error: null }, now, hhmm), null);
});
