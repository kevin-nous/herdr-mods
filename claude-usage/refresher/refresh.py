#!/usr/bin/env python3
"""Writes 5-hour and weekly Claude usage for each Claude Code login on this machine, for the claude-usage mod.

Run every 5 minutes (install.sh sets up a launchd job on macOS). Standard library only.

Accounts: ~/.claude and every ~/.claude-<name> folder with a sign-in, or the folders listed one per line in
~/.config/claude-usage/accounts ("<folder> [label]"). The sign-in is read, never refreshed or rewritten: from the
macOS Keychain (the item Claude Code itself files) or, elsewhere, <folder>/.credentials.json.

Output, in ~/.cache/claude-usage (CLAUDE_USAGE_CACHE overrides):
  <key>.json   {"label", "fetched_at", "usage"} and, when the last refresh failed, "error", "error_at" and
               "backoff_until", beside the last good figures. key: first 8 hex of sha256(folder path).
  index.json   [{"label", "file"}], the accounts in order: what the mod reads first.
Each file is written whole (a temporary file, then a rename): the mod reads them on a folder watch.
"""

import glob
import hashlib
import json
import os
import pwd
import subprocess
import sys
import time
import urllib.error
import urllib.request

USAGE_URL = "https://api.anthropic.com/api/oauth/usage"
CACHE_DIR = os.environ.get("CLAUDE_USAGE_CACHE") or os.path.expanduser("~/.cache/claude-usage")
ACCOUNTS_FILE = os.path.expanduser("~/.config/claude-usage/accounts")
# At most one request per account in this long, however often the job runs.
CACHE_TTL = 240
KEYCHAIN = sys.platform == "darwin"


def key(folder):
    return hashlib.sha256(folder.encode()).hexdigest()[:8]


def label_for(folder):
    """~/.claude -> "claude", ~/.claude-work -> "work"."""
    name = os.path.basename(folder.rstrip("/"))
    return name.removeprefix(".claude-") if name.startswith(".claude-") else name.lstrip(".") or "claude"


def keychain_service(folder):
    """The Keychain item Claude Code files a folder's sign-in under."""
    if os.path.basename(folder) == ".claude":
        return "Claude Code-credentials"
    return f"Claude Code-credentials-{key(folder)}"


def has_sign_in(folder):
    if not KEYCHAIN:
        return os.path.isfile(os.path.join(folder, ".credentials.json"))
    r = subprocess.run(["security", "find-generic-password", "-s", keychain_service(folder)],
                       capture_output=True, timeout=10)
    return r.returncode == 0


def accounts(home=None):
    """[(label, folder)]: the accounts file when there is one, else the folders with a sign-in."""
    home = home or os.path.expanduser("~")
    if os.path.exists(ACCOUNTS_FILE):
        out = []
        with open(ACCOUNTS_FILE) as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                parts = line.split(None, 1)
                folder = os.path.abspath(os.path.expanduser(parts[0]))
                out.append((parts[1].strip() if len(parts) > 1 else label_for(folder), folder))
        return out
    found = [p for p in sorted(glob.glob(os.path.join(home, ".claude*"))) if os.path.isdir(p) and has_sign_in(p)]
    return [(label_for(p), p) for p in found]


def fresh(creds):
    """(token, error) from a claudeAiOauth object."""
    if not isinstance(creds, dict):
        return None, "unexpected sign-in format"
    expires = creds.get("expiresAt")
    if expires and expires / 1000 < time.time():
        return None, "sign-in expired: run Claude Code once"
    return creds.get("accessToken"), None


def token(folder):
    """(token, error)."""
    if not KEYCHAIN:
        try:
            with open(os.path.join(folder, ".credentials.json")) as f:
                return fresh(json.load(f).get("claudeAiOauth"))
        except FileNotFoundError:
            return None, "not signed in"
        except (OSError, ValueError, AttributeError):
            return None, "unexpected sign-in format"
    service = keychain_service(folder)
    # A service can hold more than one item (one filed under another account name has no claudeAiOauth): ask for
    # the login name's first, then any.
    for who in (["-a", pwd.getpwuid(os.getuid()).pw_name], []):
        try:
            r = subprocess.run(["security", "find-generic-password", "-s", service, *who, "-w"],
                               capture_output=True, text=True, timeout=10)
        except subprocess.TimeoutExpired:
            return None, "keychain timeout"
        if r.returncode != 0:
            continue
        try:
            creds = json.loads(r.stdout).get("claudeAiOauth")
        except (ValueError, AttributeError):
            continue
        if isinstance(creds, dict):
            return fresh(creds)
    return None, "not signed in"


def fetch(tok):
    """(usage, error, retry_after_seconds)."""
    req = urllib.request.Request(USAGE_URL, headers={
        "Authorization": f"Bearer {tok}",
        "anthropic-beta": "oauth-2025-04-20",
        "Content-Type": "application/json",
    })
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            return json.loads(resp.read()), None, None
    except urllib.error.HTTPError as e:
        if e.code == 401:
            return None, "sign-in rejected: run Claude Code once", None
        if e.code == 429:
            try:
                retry = int(e.headers.get("Retry-After", ""))
            except (TypeError, ValueError):
                retry = None
            return None, "rate-limited", retry or 300
        return None, f"API error {e.code}", None
    except Exception:
        return None, "offline?", None


def read(path):
    try:
        with open(path) as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".tmp", "w") as f:
        json.dump(data, f)
    os.replace(path + ".tmp", path)


def refresh(label, folder, now=None, get_token=token, get_usage=fetch):
    """Refreshes one account's file and returns what it holds now."""
    now = now or time.time()
    path = os.path.join(CACHE_DIR, f"{key(folder)}.json")
    old = read(path)
    if old.get("usage") and now - old.get("fetched_at", 0) < CACHE_TTL and not old.get("error"):
        return old
    if now < old.get("backoff_until", 0):
        return old
    tok, err = get_token(folder)
    usage, retry = None, None
    if tok:
        usage, err, retry = get_usage(tok)
    if usage:
        data = {"label": label, "fetched_at": now, "usage": usage}
    else:
        # Keep the last good figures, and say why this refresh failed (and since when) so the row can.
        data = {k: v for k, v in old.items() if k in ("fetched_at", "usage")}
        data.update(label=label, error=err or "empty reply",
                    error_at=old.get("error_at", now) if old.get("error") == err else now)
        if retry:
            data["backoff_until"] = now + retry
        if old.get("error") != data["error"]:
            print(f"{time.strftime('%Y-%m-%d %H:%M:%S')} {label}: {data['error']}", file=sys.stderr)
    write(path, data)
    return data


def main():
    found = accounts()
    for label, folder in found:
        refresh(label, folder)
    write(os.path.join(CACHE_DIR, "index.json"),
          [{"label": label, "file": f"{key(folder)}.json"} for label, folder in found])


if __name__ == "__main__":
    main()
