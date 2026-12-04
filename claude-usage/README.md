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
  screen uses), at most once per account every 4 minutes, and it backs off when told to.
- It writes `~/.cache/claude-usage/<key>.json` per account and `index.json` listing them. The files hold the
  folder's label and the figures, never the sign-in or an email address.

`./install.sh claude-usage` copies it to `~/.local/share/herdr-mods/` and, on macOS, adds a launchd job
(`~/Library/LaunchAgents/dev.herdr-mods.claude-usage.plist`, log in `~/Library/Logs/herdr-mods-claude-usage.log`).
On Linux it prints a crontab line to add yourself.

Tests: `python3 -m unittest discover -s claude-usage/refresher` and `node --test claude-usage`.
