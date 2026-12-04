// Starts a test Herdr window that never comes to the front, never takes the keyboard and can't be seen, so taking
// screenshots never interrupts you. shots.mjs starts its window with startQuiet() instead of spawning the app itself.
//
// Herdr activates itself at launch, so `open -g -j -n` still brought a test window to the front (measured:
// frontmost for 1.5 s either way). On a Mac this runs a copy of Herdr.app, made once per Herdr version under
// ~/Library/Caches/herdr-preview, with its own bundle id and an ad hoc signature, and loads quiet.m into it: no
// activation, no Dock icon, a transparent click-through window that still draws, so `herdr-app shot` works, and input()
// clicks inside it.
// Elsewhere (Linux) it starts the app as before.
//
//   import { startQuiet } from "./quiet.mjs";
//   const window = startQuiet(herdrApp, env, logFd);   // a ChildProcess, detached, as spawn() returns

import { execFileSync, spawn } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readdirSync, readFileSync, renameSync, rmSync, statSync, utimesSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const HERE = dirname(fileURLToPath(import.meta.url));
const SOURCE = join(HERE, "quiet.m");

// The quiet copy's binary for the app at herdrApp (…/Herdr.app/Contents/MacOS/Herdr), made if missing.
export function quietCopy(herdrApp, home = process.env.HOME) {
  const bundle = dirname(dirname(dirname(herdrApp)));
  const plist = readFileSync(join(bundle, "Contents/Info.plist"), "utf8");
  const version = /CFBundleShortVersionString<\/key>\s*<string>([^<]+)/.exec(plist)?.[1] ?? "unknown";
  const tag = createHash("sha256").update(readFileSync(SOURCE)).update(herdrApp).digest("hex").slice(0, 10);
  const dir = join(home, "Library/Caches/herdr-preview", `${version}-${tag}`);
  const bin = join(dir, "Herdr.app/Contents/MacOS/Herdr");
  if (existsSync(join(dir, "ok"))) { utimesSync(dir, new Date(), new Date()); return { bin, lib: join(dir, "quiet.dylib") }; }
  const tmp = `${dir}.tmp-${process.pid}`;
  rmSync(tmp, { recursive: true, force: true });
  mkdirSync(tmp, { recursive: true });
  const x = (cmd, args) => execFileSync(cmd, args, { stdio: ["ignore", "pipe", "pipe"] });
  try {
    x("/usr/bin/ditto", [bundle, join(tmp, "Herdr.app")]);
    // Its own id, so Launch Services never opens this copy for your own Herdr.
    x("/usr/bin/plutil", ["-replace", "CFBundleIdentifier", "-string", "dev.herdr.app.preview", join(tmp, "Herdr.app/Contents/Info.plist")]);
    x("/usr/bin/plutil", ["-replace", "CFBundleName", "-string", "Herdr preview", join(tmp, "Herdr.app/Contents/Info.plist")]);
    // Ad hoc, without the hardened runtime, so the app loads quiet.dylib.
    x("/usr/bin/codesign", ["--force", "--deep", "--sign", "-", join(tmp, "Herdr.app")]);
    x("/usr/bin/clang", ["-dynamiclib", "-fobjc-arc", "-framework", "AppKit", "-framework", "UserNotifications", "-o", join(tmp, "quiet.dylib"), SOURCE]);
    x("/usr/bin/codesign", ["--force", "--sign", "-", join(tmp, "quiet.dylib")]);
    x("/usr/bin/touch", [join(tmp, "ok")]);
    // Into place only if no other preview put one there meanwhile: that one may be running.
    try { renameSync(tmp, dir); } catch (e) { if (!["ENOTEMPTY", "EEXIST"].includes(e.code)) throw e; }
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
  // Copies for an older Herdr or quiet.m (about 60 MB each), unused for a day: another checkout may still use a newer one.
  const parent = dirname(dir);
  for (const d of readdirSync(parent)) {
    const at = join(parent, d);
    try { if (at !== dir && Date.now() - statSync(at).mtimeMs > 86400000) rmSync(at, { recursive: true, force: true }); } catch { /* gone */ }
  }
  return { bin, lib: join(dir, "quiet.dylib") };
}

// Starts the window: the quiet copy on a Mac, the app itself elsewhere. env: the window's environment (HOME,
// HERDR_APP_HOME…); log: a file descriptor for its output.
export function startQuiet(herdrApp, env, log, home = process.env.HOME) {
  if (process.platform !== "darwin") return spawn(herdrApp, [], { env, stdio: ["ignore", log, log], detached: true });
  const { bin, lib } = quietCopy(herdrApp, home);
  return spawn(bin, [], { env: { ...env, DYLD_INSERT_LIBRARIES: lib, HERDR_QUIET_INPUT: inputFile(env) }, stdio: ["ignore", log, log], detached: true });
}

const inputFile = (env) => join(env.HERDR_APP_HOME, "quiet-input");

// Clicks in the quiet window (a Mac only), played by quiet.m inside the app, so they need no Accessibility permission
// and never touch the app in front. lines: "click <x> <y>", in points from the top left of a `herdr-app shot` (which is
// at 2x on a Retina screen: halve its pixels); "key [cmd-|shift-]enter|tab|escape|down|up"; "type <text>". Returns once played. There is no scroll: a synthetic wheel did not move
// a scroll area; move a page with the mod's own commands.
export function input(env, lines) {
  const file = inputFile(env);
  rmSync(`${file}.done`, { force: true });
  writeFileSync(`${file}.tmp`, `${[lines].flat().join("\n")}\n`);
  renameSync(`${file}.tmp`, file);
  const wait = new Int32Array(new SharedArrayBuffer(4));
  for (let i = 0; i < 50 && !existsSync(`${file}.done`); i++) Atomics.wait(wait, 0, 0, 100);
  if (!existsSync(`${file}.done`)) throw new Error("the quiet window did not play the input in 5 s");
  const said = readFileSync(`${file}.done`, "utf8").trim();
  if (said !== "done") throw new Error(`the quiet window did not play the input: ${said}`);
}

// Call in a preview's stop(), before its folder is deleted: a FAIL line (and exit code 1) if the window was ever
// activated, which quiet.m records. Nothing on Linux.
export function quietReport(env) {
  if (!existsSync(join(env.HERDR_APP_HOME, "quiet-activated"))) return;
  console.log("FAIL the quiet test window became active (it may have taken the keyboard); see preview/quiet.m");
  process.exitCode = 1;
}
