#!/bin/sh
# Installs these Herdr mods into the Herdr app's home (~/.config/herdr-app, or $HERDR_APP_HOME).
#
#   ./install.sh                     every pack: runthrough, status-marks, claude-usage, ft-salmon
#   ./install.sh runthrough ft-salmon   only those
#   ./install.sh --link ...          symlink the mod folders instead of copying them (for working on them)
#   ./install.sh --use ...           also switch to the status-marks layout and the ft-salmon light theme
#   ./install.sh --uninstall         remove what this script added (keys stay; see the README)
#
# It never overwrites a folder, file or key that isn't its own: a mod, theme or layout of the same name that this
# script did not put there is skipped and listed, and so is a key already bound. keys.json is backed up first.
set -eu

HERE=$(cd "$(dirname "$0")" && pwd)
APP=${HERDR_APP_HOME:-$HOME/.config/herdr-app}
MARKER=.herdr-mods
LINK=0
USE=0
UNINSTALL=0
PACKS=""
for a in "$@"; do
  case "$a" in
    --link) LINK=1 ;;
    --use) USE=1 ;;
    --uninstall) UNINSTALL=1 ;;
    runthrough|status-marks|claude-usage|ft-salmon) PACKS="$PACKS $a" ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "unknown argument: $a (packs: runthrough status-marks claude-usage ft-salmon)" >&2; exit 2 ;;
  esac
done
[ -n "$PACKS" ] || PACKS="runthrough status-marks claude-usage ft-salmon"
has() { case " $PACKS " in *" $1 "*) return 0 ;; esac; return 1; }

say() { printf '%s\n' "$*"; }
command -v python3 >/dev/null 2>&1 || { say "python3 is needed (macOS: xcode-select --install)." >&2; exit 1; }
if [ ! -d "$APP" ]; then
  say "No Herdr app home at $APP: start Herdr once, or set HERDR_APP_HOME." >&2
  exit 1
fi

LAUNCH_LABEL=dev.herdr-mods.claude-usage
PLIST=$HOME/Library/LaunchAgents/$LAUNCH_LABEL.plist
SHARE=$HOME/.local/share/herdr-mods
REAL_HOME=$(python3 -c 'import os, pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')
# The files outside mods/ this script wrote, one path under $APP per line.
OWNED=$APP/.herdr-mods-files
SKIPPED=0

owned() { [ -f "$OWNED" ] && grep -qxF "$1" "$OWNED"; }
# A file under $APP may be written if it isn't there yet or this script wrote it.
may_write() {
  if [ -e "$APP/$1" ] && ! owned "$1"; then say "SKIP $1: a file of that name is already there" >&2; SKIPPED=1; return 1; fi
}
claim() { owned "$1" || printf '%s\n' "$1" >> "$OWNED"; }

put_mod() {
  src=$1; name=$(basename "$src"); dst=$APP/mods/$name
  mkdir -p "$APP/mods"
  if [ -L "$dst" ]; then
    case "$(readlink "$dst")" in "$HERE"/*) rm "$dst" ;; *) say "SKIP mods/$name: a link to somewhere else is there" >&2; SKIPPED=1; return 1 ;; esac
  elif [ -e "$dst" ]; then
    if [ -f "$dst/$MARKER" ]; then rm -rf "$dst"; else say "SKIP mods/$name: a folder of that name is already there" >&2; SKIPPED=1; return 1; fi
  fi
  if [ "$LINK" = 1 ]; then ln -s "$src" "$dst"; else cp -R "$src" "$dst"; : > "$dst/$MARKER"; fi
  say "mods/$name"
  if command -v herdr-app >/dev/null 2>&1 && [ -S "$APP/herdr-app.sock" ]; then
    HERDR_APP_HOME=$APP herdr-app check "$dst" >/dev/null 2>&1 || say "  herdr-app check found a problem: run herdr-app check $dst" >&2
  fi
}

remove_mod() {
  dst=$APP/mods/$1
  if [ -L "$dst" ]; then case "$(readlink "$dst")" in "$HERE"/*) rm "$dst"; say "removed mods/$1" ;; esac
  elif [ -f "$dst/$MARKER" ]; then rm -rf "$dst"; say "removed mods/$1"; fi
}

merge_keys() {
  python3 - "$APP/keys.json" "$1" <<'PY'
import json, os, shutil, sys, time
mine, theirs = sys.argv[1], sys.argv[2]
add = json.load(open(theirs))
keys = json.load(open(mine)) if os.path.exists(mine) else {}
added, taken = [], []
for section, binds in add.items():
    have = keys.setdefault(section, {})
    for key, action in binds.items():
        if have.get(key) == action:
            continue
        if key in have:
            taken.append(f"{section} {key} (now {have[key]!r}, wanted {action!r})")
            continue
        have[key] = action
        added.append(f"{section} {key} -> {action}")
if added:
    if os.path.exists(mine):
        shutil.copy(mine, f"{mine}.bak-herdr-mods-{time.strftime('%Y%m%d%H%M%S')}")
    tmp = mine + ".tmp"
    with open(tmp, "w") as f:
        json.dump(keys, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, mine)
for a in added:
    print(f"key {a}")
for t in taken:
    print(f"key left alone: {t}", file=sys.stderr)
PY
}

# Herdr's own main layout with the status mods in place of its tabs, agents list and pane header, and the usage panel
# above the sidebar's footer.
write_layout() {
  python3 - "$APP/layouts" "$1" "$2" <<'PY'
import json, os, sys
folder, marks, usage = sys.argv[1], sys.argv[2] == "1", sys.argv[3] == "1"
src = os.path.join(folder, "main.json")
if not os.path.exists(src):
    sys.exit(f"no {src}: start Herdr once so it writes its own layouts")
layout = json.load(open(src))
# Herdr up to 0.1.18 draws these with tabs, agents and pane; from 0.1.19 with sheet-tabs, sheet-side (part "agents")
# and sheet-pane.
swap = {"tabs": "status-tabs", "sheet-tabs": "status-tabs", "agents": "status-agents", "pane": "status-pane",
        "sheet-pane": "status-pane"} if marks else {}
def walk(node):
    if isinstance(node, dict):
        c = node.get("content")
        if isinstance(c, dict) and marks and c.get("mod") == "sheet-side" and (c.get("props") or {}).get("part") == "agents":
            node["content"] = c = {"mod": "status-agents"}
        if isinstance(c, dict) and c.get("mod") in swap:
            node["content"] = c = {"mod": swap[c["mod"]]}
        kids = node.get("children")
        if usage and isinstance(kids, list) and node.get("id") == "sidebar":
            at = next((i for i, k in enumerate(kids) if isinstance(k, dict) and k.get("id") == "sidebar-footer"), len(kids))
            if not any(isinstance(k, dict) and k.get("id") == "usage" for k in kids):
                kids.insert(at, {"id": "usage", "type": "block", "size": {"px": 112}, "content": {"mod": "claude-usage"}})
        for v in node.values():
            walk(v)
    elif isinstance(node, list):
        for v in node:
            walk(v)
walk(layout)
layout.pop("cloned_from", None)
out = os.path.join(folder, "status-marks.json")
with open(f"{out}.tmp{os.getpid()}", "w") as f:
    json.dump(layout, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.replace(f"{out}.tmp{os.getpid()}", out)
print("layouts/status-marks.json")
PY
}

set_theme() {
  python3 - "$APP/settings.json" <<'PY'
import json, os, sys
path = sys.argv[1]
try:
    s = json.load(open(path)) if os.path.exists(path) else {}
except ValueError:
    sys.exit(f"{path} is not valid JSON: the light theme was not set")
theme = s.get("theme")
dark = theme.get("dark") if isinstance(theme, dict) else theme if isinstance(theme, str) else None
s["theme"] = {"light": "ft-salmon", **({"dark": dark} if dark else {})}
with open(path + ".tmp", "w") as f:
    json.dump(s, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.replace(path + ".tmp", path)
print("settings.json: light theme ft-salmon")
PY
}

install_refresher() {
  mkdir -p "$SHARE"
  cp "$HERE/claude-usage/refresher/refresh.py" "$HERE/claude-usage/refresher/claude-pick" "$SHARE/"
  say "$SHARE/refresh.py, $SHARE/claude-pick"
  mkdir -p "$HOME/.local/bin"
  if [ -L "$HOME/.local/bin/claude-pick" ] && [ "$(readlink "$HOME/.local/bin/claude-pick")" = "$SHARE/claude-pick" ]; then :
  elif [ -e "$HOME/.local/bin/claude-pick" ] || [ -L "$HOME/.local/bin/claude-pick" ]; then say "SKIP ~/.local/bin/claude-pick: something of that name is already there" >&2; SKIPPED=1
  else ln -s "$SHARE/claude-pick" "$HOME/.local/bin/claude-pick"; say "~/.local/bin/claude-pick"; fi
  if [ "$(uname -s)" = Darwin ]; then
    mkdir -p "$(dirname "$PLIST")" "$HOME/Library/Logs"
    PY3=$(command -v python3)
    cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LAUNCH_LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$PY3</string><string>$SHARE/refresh.py</string></array>
  <key>StartInterval</key><integer>300</integer>
  <key>RunAtLoad</key><true/>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/herdr-mods-claude-usage.log</string>
</dict>
</plist>
PL
    say "$PLIST"
    # launchctl acts on the logged-in user's session whatever HOME says: only load the job for the real home.
    if [ "$HOME" = "$REAL_HOME" ]; then
      launchctl bootout "gui/$(id -u)/$LAUNCH_LABEL" 2>/dev/null || true
      if launchctl bootstrap "gui/$(id -u)" "$PLIST"; then say "launchd job $LAUNCH_LABEL loaded (every 5 minutes)"
      else say "launchctl could not load $PLIST: run launchctl bootstrap gui/$(id -u) $PLIST" >&2; fi
    else
      say "launchd job not loaded: HOME is not your real home (a test install)"
    fi
  else
    say "Not macOS: run it every 5 minutes yourself, e.g. a crontab line:"
    say "  */5 * * * * python3 $SHARE/refresh.py"
  fi
  # launchd's RunAtLoad has just run it on a real install.
  [ "$HOME" = "$REAL_HOME" ] && [ "$(uname -s)" = Darwin ] && return 0
  python3 "$SHARE/refresh.py" || say "the first refresh failed; see the panel or run it by hand" >&2
}

if [ "$UNINSTALL" = 1 ]; then
  THEME_OWNED=0
  if owned themes/ft-salmon.json; then THEME_OWNED=1; fi
  for m in runthrough status-tabs status-agents status-pane claude-usage; do remove_mod "$m"; done
  if [ -f "$OWNED" ]; then
    while IFS= read -r f; do [ -n "$f" ] && rm -f "$APP/$f" && say "removed $f"; done < "$OWNED"
    rm -f "$OWNED"
  fi
  # A light theme that is gone would leave Herdr on a missing theme.
  if [ "$THEME_OWNED" = 1 ]; then python3 - "$APP/settings.json" <<'PY' || say "settings.json not changed" >&2
import json, os, sys
path = sys.argv[1]
try:
    s = json.load(open(path)) if os.path.exists(path) else {}
except ValueError:
    sys.exit(f"{path} is not valid JSON")
t = s.get("theme")
if isinstance(t, dict) and t.get("light") == "ft-salmon":
    del t["light"]
    if not t:
        del s["theme"]
    with open(path, "w") as f:
        json.dump(s, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print("settings.json: light theme back to Herdr's default")
PY
  fi
  if [ -f "$PLIST" ]; then
    if [ "$HOME" = "$REAL_HOME" ]; then launchctl bootout "gui/$(id -u)/$LAUNCH_LABEL" 2>/dev/null || true; fi
    rm -f "$PLIST"
  fi
  if [ -L "$HOME/.local/bin/claude-pick" ] && [ "$(readlink "$HOME/.local/bin/claude-pick")" = "$SHARE/claude-pick" ]; then
    rm "$HOME/.local/bin/claude-pick"
  fi
  rm -rf "$SHARE"
  say "Done. Keys this script added are still in keys.json (a backup from before is beside it)."
  exit 0
fi

# A pack's keys go in only when all its mods did.
if has runthrough && put_mod "$HERE/runthrough/mods/runthrough"; then merge_keys "$HERE/runthrough/keys.json"; fi
M=0
if has status-marks; then
  M=1
  for m in status-tabs status-agents status-pane; do put_mod "$HERE/status-marks/mods/$m" || M=0; done
  if [ "$M" = 1 ]; then merge_keys "$HERE/status-marks/keys.json"; fi
fi
U=0
if has claude-usage && put_mod "$HERE/claude-usage/mods/claude-usage"; then U=1; install_refresher; fi
T=0
if has ft-salmon && may_write themes/ft-salmon.json; then
  mkdir -p "$APP/themes"
  cp "$HERE/ft-salmon/themes/ft-salmon.json" "$APP/themes/ft-salmon.json"
  claim themes/ft-salmon.json
  say "themes/ft-salmon.json"
  T=1
fi
L=0
if [ "$M$U" != 00 ] && [ ! -f "$APP/layouts/main.json" ]; then
  say "SKIP layouts/status-marks.json: no layouts/main.json yet; start Herdr once and run this again" >&2; SKIPPED=1
elif [ "$M$U" != 00 ] && may_write layouts/status-marks.json; then
  write_layout "$M" "$U"; claim layouts/status-marks.json; L=1
fi

if [ "$USE" = 1 ]; then
  if [ "$T" = 1 ]; then set_theme || SKIPPED=1; fi
  if [ "$L" = 1 ] && command -v herdr-app >/dev/null 2>&1; then
    if HERDR_APP_HOME=$APP herdr-app do layout.switch '{"name":"status-marks"}' >/dev/null; then say "switched to the status-marks layout"
    else say "could not switch layout: press ctrl-shift-l in Herdr" >&2; fi
  fi
elif [ "$L" = 1 ]; then
  say "Switch layout: ctrl-shift-l, or herdr-app do layout.switch '{\"name\":\"status-marks\"}'"
fi
if [ "$SKIPPED" = 1 ]; then say "Some parts were skipped (listed above): rename or remove what is in the way and run again." >&2; exit 3; fi
exit 0
