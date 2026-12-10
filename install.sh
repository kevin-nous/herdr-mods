#!/bin/sh
# Installs these Herdr mods into the Herdr app's home (~/.config/herdr-app, or $HERDR_APP_HOME).
#
#   ./install.sh                     both mod packs: status-marks, ft-salmon
#   ./install.sh ft-salmon           only that one
#   ./install.sh notch               the notch app (macOS): builds it, puts it in ~/Applications, starts it at login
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
    status-marks|ft-salmon|notch) PACKS="$PACKS $a" ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "unknown argument: $a (packs: status-marks ft-salmon notch)" >&2; exit 2 ;;
  esac
done
[ -n "$PACKS" ] || PACKS="status-marks ft-salmon"
has() { case " $PACKS " in *" $1 "*) return 0 ;; esac; return 1; }

say() { printf '%s\n' "$*"; }
command -v python3 >/dev/null 2>&1 || { say "python3 is needed (macOS: xcode-select --install)." >&2; exit 1; }
if [ ! -d "$APP" ]; then
  say "No Herdr app home at $APP: start Herdr once, or set HERDR_APP_HOME." >&2
  exit 1
fi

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

# Herdr's own main layout with the status mods in place of its tabs, agents list and pane header.
write_layout() {
  python3 - "$APP/layouts" <<'PY'
import json, os, sys
folder = sys.argv[1]
src = os.path.join(folder, "main.json")
if not os.path.exists(src):
    sys.exit(f"no {src}: start Herdr once so it writes its own layouts")
layout = json.load(open(src))
# Herdr up to 0.1.18 draws these with tabs, agents and pane; from 0.1.19 with sheet-tabs, sheet-side (part "agents")
# and sheet-pane.
swap = {"tabs": "status-tabs", "sheet-tabs": "status-tabs", "agents": "status-agents", "pane": "status-pane",
        "sheet-pane": "status-pane"}
def walk(node):
    if isinstance(node, dict):
        c = node.get("content")
        if isinstance(c, dict) and c.get("mod") == "sheet-side" and (c.get("props") or {}).get("part") == "agents":
            node["content"] = c = {"mod": "status-agents"}
        if isinstance(c, dict) and c.get("mod") in swap:
            node["content"] = c = {"mod": swap[c["mod"]]}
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


NOTCH_APP="$HOME/Applications/Herdr Notch.app"
NOTCH_ID=dev.herdr-mods.notch
NOTCH_AGENT="$HOME/Library/LaunchAgents/$NOTCH_ID.plist"
notch_ours() { [ "$(defaults read "$NOTCH_APP/Contents/Info" CFBundleIdentifier 2>/dev/null)" = "$NOTCH_ID" ]; }

install_notch() {
  [ "$(uname)" = Darwin ] || { say "SKIP notch: it is a macOS app" >&2; SKIPPED=1; return 1; }
  if [ -e "$NOTCH_APP" ] && ! notch_ours; then say "SKIP notch: a different $NOTCH_APP is there" >&2; SKIPPED=1; return 1; fi
  mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
  "$HERE/notch/build.sh" "$HOME/Applications" >/dev/null 2>"$HOME/Library/Logs/herdr-notch-build.log" || { say "notch: the build failed (run notch/build.sh to see why)" >&2; SKIPPED=1; return 1; }
  cat > "$NOTCH_AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$NOTCH_ID</string>
	<key>ProgramArguments</key><array><string>$NOTCH_APP/Contents/MacOS/HerdrNotch</string></array>
	<key>RunAtLoad</key><true/>
	<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
	<key>ProcessType</key><string>Interactive</string>
	<key>StandardErrorPath</key><string>$HOME/Library/Logs/herdr-notch.log</string>
</dict>
</plist>
PLIST
  launchctl bootout "gui/$(id -u)/$NOTCH_ID" >/dev/null 2>&1 || true
  # bootout returns before the old job is gone, so the first bootstrap after an upgrade can fail.
  for _ in 1 2 3 4 5; do
    if launchctl bootstrap "gui/$(id -u)" "$NOTCH_AGENT" 2>/dev/null; then
      say "Herdr Notch.app in ~/Applications, started, and starts at login"; return 0
    fi
    sleep 1
  done
  say "notch: built, but launchd would not start it: launchctl bootstrap gui/$(id -u) $NOTCH_AGENT" >&2; SKIPPED=1; return 1
}

remove_notch() {
  if [ -f "$NOTCH_AGENT" ]; then
    launchctl bootout "gui/$(id -u)/$NOTCH_ID" >/dev/null 2>&1 || true
    rm -f "$NOTCH_AGENT"; say "removed the notch's login item"
  fi
  if [ -e "$NOTCH_APP" ] && notch_ours; then rm -rf "$NOTCH_APP"; say "removed ~/Applications/Herdr Notch.app"; fi
}

if [ "$UNINSTALL" = 1 ]; then
  remove_notch
  THEME_OWNED=0
  if owned themes/ft-salmon.json; then THEME_OWNED=1; fi
  for m in status-tabs status-agents status-pane; do remove_mod "$m"; done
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
  say "Done. Keys this script added are still in keys.json (a backup from before is beside it)."
  exit 0
fi

# A pack's keys go in only when all its mods did.
M=0
if has status-marks; then
  M=1
  for m in status-tabs status-agents status-pane; do put_mod "$HERE/status-marks/mods/$m" || M=0; done
  if [ "$M" = 1 ]; then merge_keys "$HERE/status-marks/keys.json"; fi
fi
T=0
if has ft-salmon && may_write themes/ft-salmon.json; then
  mkdir -p "$APP/themes"
  cp "$HERE/ft-salmon/themes/ft-salmon.json" "$APP/themes/ft-salmon.json"
  claim themes/ft-salmon.json
  say "themes/ft-salmon.json"
  T=1
fi
if has notch; then install_notch || true; fi
L=0
if [ "$M" = 1 ] && [ ! -f "$APP/layouts/main.json" ]; then
  say "SKIP layouts/status-marks.json: no layouts/main.json yet; start Herdr once and run this again" >&2; SKIPPED=1
elif [ "$M" = 1 ] && may_write layouts/status-marks.json; then
  write_layout; claim layouts/status-marks.json; L=1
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
