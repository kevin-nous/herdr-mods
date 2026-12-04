#!/usr/bin/env node
// Installs every pack with ./install.sh into a separate, throwaway Herdr window (its own HOME, app home and
// herdr-core, never your own window or agents), fills it with made-up agents and usage figures, checks each mod with
// `herdr-app check`, and saves screenshots in light (ft-salmon) and dark (graphite) to shots/. Then it quits the
// window, stops its core and deletes everything it made.
//   node preview/shots.mjs [--look light|dark] [--keep] [--out <dir>]
// HERDR_APP (the Herdr binary) and HERDR_CORE (herdr-core) override where they are looked for. On a Mac the window is
// started with quiet.mjs: it never comes to the front, takes the keyboard or shows.

import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, openSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { quietReport, startQuiet } from "./quiet.mjs";

const HERE = dirname(fileURLToPath(import.meta.url));
const REPO = dirname(HERE);
const arg = (name) => { const i = process.argv.indexOf(name); return i > 0 ? process.argv[i + 1] : null; };
const OUT = arg("--out") ?? join(REPO, "shots");
const keep = process.argv.includes("--keep");
const look = arg("--look");
if (!look) {
  let failed = false;
  // Made-up agents can race the window's start (a done agent looked at turns idle): a look that fails runs again,
  // at most three times.
  for (const l of ["light", "dark"]) {
    for (let i = 1; ; i++) {
      try { execFileSync(process.execPath, [fileURLToPath(import.meta.url), ...process.argv.slice(2), "--look", l], { stdio: "inherit" }); break; }
      catch { if (i === 3) { failed = true; break; } console.log(`${l}: run ${i} failed, trying again`); }
    }
  }
  process.exit(failed ? 1 : 0);
}

const W = 1460, H = 900;
const sleep = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
const realHome = process.env.HOME;
const first = (...paths) => paths.find((p) => p && existsSync(p));
const herdrApp = realpathSync(first(process.env.HERDR_APP, join(realHome, ".local/bin/herdr-app"), "/Applications/Herdr.app/Contents/MacOS/Herdr",
  join(realHome, "Applications/Herdr.app/Contents/MacOS/Herdr")) ?? "herdr-app");
const hc = realpathSync(first(process.env.HERDR_CORE, join(realHome, ".local/bin/hc"), join(realHome, ".local/bin/herdr-core")) ?? "hc");
// A short folder: macOS limits a socket path to about 100 characters.
const base = realpathSync(mkdtempSync("/tmp/hm-"));
const home = join(base, "home"), app = join(home, ".config/herdr-app");
const env = { PATH: `${home}/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin`, HOME: home, SHELL: "/bin/zsh", TERM: "xterm-256color",
  LANG: "en_US.UTF-8", HERDR_APP_HOME: app };
const run = (cmd, args, opts = {}) => execFileSync(cmd, args, { env, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"], ...opts });
const herdr = (command, args = {}) => JSON.parse(run(herdrApp, ["do", command, JSON.stringify(args)]) || "{}");
const write = (file, value) => { mkdirSync(dirname(file), { recursive: true }); writeFileSync(file, typeof value === "string" ? value : JSON.stringify(value, null, 2)); };
const until = (ok, ms = 8000) => { for (const end = Date.now() + ms; Date.now() < end; sleep(150)) { try { if (ok()) return true; } catch { /* not yet */ } } return false; };
let window = null, corePid = null, failures = 0;
const check = (ok, what) => { console.log(`${ok ? "PASS" : "FAIL"} ${look}: ${what}`); if (!ok) failures++; };

// A made-up agent: reports a state to Herdr and draws a fixed screen. Done needs a turn that ended (working, then
// done) while nobody looked: fake-waiting.mjs reports that.
const agent = (status, title, screen) => {
  const script = status === "done" || status === "blocked" ? "fake-waiting.mjs" : "fake-agent.mjs";
  const argv = [process.execPath, join(HERE, script), status, title, screen, base];
  return status === "done" ? ["/bin/sh", "-c", 'sleep 3; exec "$@"', "sh", ...argv] : argv;
};
const SCREENS = {
  working: "Reading src/router.ts\\n\\n● Updating the route table for /settings…",
  blocked: "Edit src/db/migrate.ts?\\n\\n❯ 1. Yes\\n  2. Yes, and don't ask again this session\\n  3. No, and tell Claude what to do differently",
  done: "Done. The flaky test was a race on the cache warm-up; it now awaits the first fill.\\n\\n3 files changed.",
  idle: "Ready when you are.",
};

function usage() {
  const now = Date.now() / 1000;
  const at = (h) => new Date((now + h * 3600) * 1000).toISOString();
  const cache = join(home, ".cache/claude-quota");
  const accounts = [
    ["claude", { fetched_at: now - 60, usage: { five_hour: { utilization: 23, resets_at: at(3.2) }, seven_day: { utilization: 41, resets_at: at(70) } } }],
    ["work", { fetched_at: now - 90, usage: { five_hour: { utilization: 86.4, resets_at: at(0.7) }, seven_day: { utilization: 99.6, resets_at: at(20) } } }],
    ["side", { fetched_at: now - 3600, usage: { five_hour: { utilization: 5, resets_at: at(1) }, seven_day: { utilization: 8, resets_at: at(100) } },
      error: "rate-limited", error_at: now - 1500, backoff_until: now + 1200 }],
  ];
  write(join(cache, "index.json"), accounts.map(([label], i) => ({ label, file: `fake${i}.json` })));
  accounts.forEach(([label, data], i) => write(join(cache, `fake${i}.json`), { label, ...data }));
}

function prepare() {
  const version = run(herdrApp, ["--version"]).trim().split(/\s+/).pop();
  write(join(app, "settings.json"), { core: hc, telemetry: false, sounds: { enabled: false }, appearance: look,
    theme: { dark: "graphite" }, zoom: 1.2, option_as_alt: "on" });
  write(join(app, "window.json"), { state: "windowed", bounds: [40, 40, W, H] });
  write(join(app, "shared.json"), { "frame.welcomed": "finished" });
  // Every release's notes as already seen, so Herdr's "What's new" never opens over the shot.
  const seen = Array.from({ length: 4 }, (_, a) => Array.from({ length: 100 }, (_, b) => `0.${a}.${b}`)).flat();
  write(join(app, "update-notes.json"), { last_run: version, presented: seen });
  write(join(home, ".zshrc"), "PROMPT='%~ %# '\n");
  mkdirSync(join(home, ".local/bin"), { recursive: true });
  for (const name of ["herdr-core", "hc"]) symlinkSync(hc, join(home, ".local/bin", name));
  symlinkSync(herdrApp, join(home, ".local/bin/herdr-app"));
}

function start() {
  const log = openSync(join(base, "app.log"), "a");
  window = startQuiet(herdrApp, env, log);
  if (!until(() => (run(herdrApp, ["status"]), true), 30000)) throw new Error(`the preview window did not start; see ${join(base, "app.log")}`);
  corePid = JSON.parse(run(hc, ["server", "status", "--json"])).pid;
  if (!until(() => existsSync(join(app, "layouts/main.json")) && existsSync(join(app, "mods/workspace-chrome")), 20000)) {
    throw new Error("Herdr did not write its own layouts and mods");
  }
}

function stop() {
  quietReport(env);
  try { run(herdrApp, ["do", "app.quit"]); } catch { /* already gone */ }
  sleep(1500);
  try { if (window) process.kill(-window.pid); } catch { /* already gone */ }
  try { run(hc, ["server", "stop"]); } catch { /* not running */ }
  sleep(500);
  try { if (corePid) { process.kill(corePid, 0); process.kill(corePid, "SIGKILL"); } } catch { /* stopped */ }
  try { run("/usr/bin/pkill", ["-KILL", "-f", `preview/fake-(agent|waiting)\\.mjs .* ${base}$`]); } catch { /* none left */ }
  // Anything else still holding this run's folder (a terminal holder of its core).
  try { run("/usr/bin/pkill", ["-KILL", "-f", base]); } catch { /* none left */ }
  rmSync(base, { recursive: true, force: true });
}

// A crop of the last full shot, in points of the window (the shot is at the screen's scale).
// sips leaves a crop that reaches the image's edge uncut: keep every crop a point inside.
function crop(full, name, x, y, w, h) {
  const px = JSON.parse(run("/usr/bin/sips", ["-g", "pixelWidth", full]).match(/pixelWidth: (\d+)/)[1]);
  const s = px / W;
  const file = join(OUT, `${name}-${look}.png`);
  run("/usr/bin/sips", ["-c", String(Math.round(h * s)), String(Math.round(w * s)), "--cropOffset", String(Math.round(y * s)), String(Math.round(x * s)), full, "--out", file]);
  console.log(`saved ${file}`);
}

function shot(name) {
  mkdirSync(OUT, { recursive: true });
  const file = join(OUT, `${name}-${look}.png`);
  run(herdrApp, ["shot", file]);
  console.log(`saved ${file}`);
  return file;
}

for (const sig of ["SIGINT", "SIGTERM"]) process.on(sig, () => { stop(); process.exit(130); });
try {
  prepare();
  start();
  // The install under test: the repo's own script, as a person would run it.
  console.log(run(join(REPO, "install.sh"), ["--use"]).trim().split("\n").map((l) => `  install: ${l}`).join("\n"));
  usage();
  for (const m of ["runthrough", "status-tabs", "status-agents", "status-pane", "claude-usage"]) {
    let out = "";
    try { out = run(herdrApp, ["check", join(app, "mods", m)], { stdio: ["ignore", "pipe", "pipe"] }); check(true, `herdr-app check ${m}`); }
    catch (e) { check(false, `herdr-app check ${m}: ${String(e.stderr || e.stdout || e.message).trim()}`); }
    if (out.trim()) console.log(`  ${out.trim().split("\n").join("\n  ")}`);
  }
  // install.sh --use switched already; once more in case the window had not read the new layout file yet.
  sleep(1000);
  herdr("layout.switch", { name: "status-marks" });

  const errors = () => JSON.parse(run(herdrApp, ["status"])).errors ?? [];
  check(until(() => JSON.parse(run(herdrApp, ["status"])).layout === "status-marks") && errors().length === 0,
    `the status-marks layout is on, with no errors (${JSON.stringify(errors())})`);
  const sp = herdr("space.new", { name: "web-app", folder: home, tab: "router", argv: agent("working", "router", SCREENS.working) });
  const tabs = { working: sp };
  for (const s of ["blocked", "done", "idle"]) tabs[s] = herdr("tab.new", { space: sp.space, name: { blocked: "migrations", done: "flaky-test", idle: "docs" }[s], folder: home, argv: agent(s, s, SCREENS[s]) });
  herdr("tab.new", { space: sp.space, name: "shell", folder: home, argv: ["/bin/zsh"] });
  const panes = herdr("tab.new", { space: sp.space, name: "review", folder: home, argv: agent("working", "review: auth flow", SCREENS.working) });
  const split = ["blocked", "done"].map((s) => herdr("pane.split", { direction: "right", argv: agent(s, s === "blocked" ? "ask: delete old rows?" : "release notes", SCREENS[s]) }));
  const sp2 = herdr("space.new", { name: "api", folder: home, tab: "rate-limits", argv: agent("blocked", "rate-limits", SCREENS.blocked) });
  // Done shows only for a turn that ended while nobody looked: look elsewhere while they finish.
  herdr("pane.focus", { terminal: panes.terminal });
  herdr("space.select", { id: sp2.space });
  sleep(6000);
  herdr("space.select", { id: sp.space });
  herdr("tab.select", { id: panes.tab });
  herdr("pane.focus", { terminal: panes.terminal });
  // Long enough for the "needs you" toasts to go.
  sleep(9000);
  const shown = JSON.parse(run(herdrApp, ["ls"])).spaces.flatMap((s) => s.tabs.flatMap((c) => c.terminals));
  const st = (t) => shown.find((x) => x.terminal === t)?.status;
  check(st(tabs.done.terminal) === "done" && st(split[1].terminal) === "done", `the done agents show done (${st(tabs.done.terminal)}, ${st(split[1].terminal)})`);
  check(st(tabs.blocked.terminal) === "blocked" && st(sp2.terminal) === "blocked", "the asking agents show blocked");

  // Herdr's own what's-new and update notices would cover the panes.
  for (const id of JSON.parse(run(herdrApp, ["status"])).overlays ?? []) { try { herdr("overlay.close", { id }); } catch { /* not closable */ } }
  sleep(500);
  const full = shot("window");
  // Layout pixels are points × the window's zoom (1.2): the 268 px sidebar is 322 pt wide.
  const Z = 1.2, SIDE = 268 * Z;
  // The whole window above the bottom 66 pt, where Herdr's own update toast sits (no command closes it).
  crop(full, "overview", 1, 1, W - 2, H - 66);  // at a 0,0 offset sips centres the crop instead
  crop(full, "status-tabs", SIDE, 1, W - SIDE - 2, 47);
  crop(full, "status-agents", 0, 380, SIDE, 345);
  crop(full, "claude-usage", 0, 722, SIDE, 108);
  crop(full, "status-pane", SIDE, 54, W - SIDE - 2, 44);
  rmSync(full);

  // The run-through: ⌥E opens the oldest asking agent; skip to the next; the end card.
  const shared = () => JSON.parse(readFileSync(join(app, "shared.json"), "utf8")).runthrough ?? {};
  const landed = (t) => shared().active === true && shared().pane && !shared().cover && (!t || shared().terminal === t);
  herdr("mod.open", { name: "runthrough" });
  check(until(() => landed()), `⌥E: an asking agent is up (${JSON.stringify(shared().seen)})`);
  check(JSON.stringify(shared().herdr?.rows?.map((r) => r.terminal).sort()) === JSON.stringify([tabs.blocked.terminal, split[0].terminal, sp2.terminal].sort()),
    "the run holds the three asking agents and nothing else");
  sleep(400);
  shot("runthrough");
  herdr("runthrough.skip");
  check(until(() => landed() && shared().seen?.length === 2), "⌥E again skips to the next");
  // An answer moves the run on by itself: type into the shown pane (the made-up agent takes any key as its answer).
  const now = shared().terminal;
  run(hc, ["send", "--force", now, "1"]);
  check(until(() => landed() && shared().seen?.length === 3), "answering the shown agent brings up the next by itself");
  herdr("runthrough.skip");
  check(until(() => shared().active === false, 4000), "past the last one the run ends");
  sleep(250);
  shot("runthrough-end");
  sleep(1800);
  check(errors().length === 0, `no errors from Herdr at the end (${JSON.stringify(errors())})`);

  if (keep) { console.log("The window stays open; Ctrl-C closes it and cleans up."); setInterval(() => {}, 1 << 30); }
  else stop();
  process.exit(failures ? 1 : process.exitCode ?? 0);
} catch (e) {
  console.error(String(e?.stderr || e?.message || e));
  try { console.error(execFileSync("/usr/bin/tail", ["-20", join(base, "app.log")], { encoding: "utf8" })); } catch { /* no log */ }
  stop();
  process.exit(1);
}
