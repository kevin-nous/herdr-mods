# Claude usage

![The usage panel: two accounts with figures, one rate-limited](../shots/claude-usage-light.png)

Under the sidebar, one row per Claude Code login on this machine: 5-hour use and when it resets on the left, the
weekly figures on the right, each coloured by how close it is: the theme's done colour, its working colour past
80%, and its needs-you colour, bold, at the limit. A row fades when its
figures are over 15 minutes old, and if the last refresh failed it says why ("rate-limited · retry 18:33"; hover for
since when).

## The refresher

[refresher/refresh.py](refresher/refresh.py) (Python standard library only) writes the figures every 5 minutes:

- Accounts: `~/.claude` and every `~/.claude-<name>` folder that has a sign-in, labelled `claude` and `<name>`. To
  choose them yourself, list them in `~/.config/claude-usage/accounts`, one per line: `~/.claude-work Work`.
- The sign-in is read, never refreshed or changed: on macOS from the Keychain item Claude Code itself keeps, elsewhere
  from `<folder>/.credentials.json`. It's sent only to Anthropic's own usage endpoint (the one Claude Code's `/usage`
  screen uses), about once per account every 5 minutes, and it backs off when told to.
- It writes `~/.cache/claude-quota/<key>.json` per account and `index.json` listing them. The files hold the
  folder's label and the figures, never the sign-in or an email address.

`./install.sh claude-usage` copies it to `~/.local/share/herdr-mods/` and, on macOS, adds a launchd job
(`~/Library/LaunchAgents/dev.herdr-mods.claude-usage.plist`, log in `~/Library/Logs/herdr-mods-claude-usage.log`).
On Linux it prints a crontab line to add yourself.

## The cache files

Anything can read these: the panel, `claude-pick`, your own scripts, an agent deciding where to send work. The refresher
only adds fields, never renames or removes them.

- `~/.cache/claude-quota/<key>.json`, one per account, where `<key>` is the first 8 hex characters of the SHA-256 of
  the account's config folder as an absolute path, `~` expanded and no trailing slash (e.g. `/Users/you/.claude-work`).
- `~/.cache/claude-quota/index.json`: `[{"label": "work", "file": "1a2b3c4d.json"}, ...]`.

```json
{
  "label": "work",
  "fetched_at": 1764849600.0,
  "usage": {
    "five_hour": {"utilization": 12.0, "resets_at": "2026-12-04T15:00:00+00:00"},
    "seven_day": {"utilization": 40.0, "resets_at": "2026-12-09T09:00:00+00:00"}
  },
  "error": "rate-limited",
  "error_at": 1764849900.0,
  "backoff_until": 1764850200.0
}
```

- `fetched_at`: Unix seconds when `usage` was fetched. Treat figures over 15 minutes old as stale.
- `usage`: Anthropic's usage reply as it came. `utilization` is a percentage (0-100); a window can be `null`.
- `error`, `error_at`, `backoff_until`: only while the last refresh failed. `usage` then still holds the last good
  figures.

## claude-pick

[refresher/claude-pick](refresher/claude-pick) ranks the accounts the refresher knows by room left: usable accounts
first, by 5-hour use then weekly use. An account is left out at 90% of either window, when it has no sign-in, or when
it has no figures yet. An account whose last refresh failed, or whose figures are over 15 minutes old, still ranks on its last figures:
`error` says why, and `stale` marks old ones.
`claude-pick --cmd` prints only the command for the best one, and `claude-pick --json` prints
`{"best": "<command or null>", "accounts": [...]}`, each account with `label`, `config_dir`, `command`, `state`
(`ok`, `near limit`, `signed out`, `no data`), `usable`, `five_hour`, `seven_day`, `five_hour_resets_at`,
`minutes_old`, `stale` and `error`. It exits 1 when no account is usable.

It doesn't move an agent that is already running onto another account: that needs moving a live session between
config folders, which Herdr doesn't offer, so start the next one with `claude-pick --cmd` instead.

Tests: `python3 -m unittest discover -s claude-usage/refresher` and `node --test claude-usage`.
