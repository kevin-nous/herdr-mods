# herdr-mods

Mods for [Herdr](https://herdr.dev), the desktop app for terminals and coding agents: state marks on every agent's tab,
list row and pane header, and a warm light theme.

Two packs that used to live here have their own repos now:

- [herdr-runthrough](https://github.com/kevin-nous/herdr-runthrough): press ⌥E to answer every agent that's asking
  for you, one after another.
- [claude-pick](https://github.com/kevin-nous/claude-pick): with several Claude Code accounts, says which one to start
  the next session on. A plain command that needs no Herdr, with an optional usage panel for Herdr.

![The status marks and the ft-salmon theme together](shots/overview-light.png)
![The same in dark, with Herdr's graphite theme](shots/overview-dark.png)

| Pack | What it does |
|---|---|
| [status-marks](status-marks/README.md) | Every agent's tab, row in the Agents list and pane header starts with its state: a spinner while working, a ! when it needs you, a check when done, a ring when idle. The Agents list groups by whose turn it is. |
| [ft-salmon](ft-salmon/README.md) | A warm, pink-newsprint light theme, with a terminal palette in the same tones. |
| [notch](notch/README.md) | A Mac app, not a mod: your agents in the notch while you're in another app, the ones asking for you first, answered right there. GPL-3.0. |

## Install

```sh
git clone https://github.com/kevin-nous/herdr-mods && cd herdr-mods
./install.sh            # both packs; or name one: ./install.sh ft-salmon
./install.sh --use      # and switch to the status-marks layout and the ft-salmon light theme
./install.sh notch      # the notch app (macOS, needs Swift)
```

Herdr must have run once (so `~/.config/herdr-app` exists), and the script needs `python3`. It copies each mod into
`~/.config/herdr-app/mods`, adds the packs' keys to your `keys.json` only where the key is free (it lists any it left
alone, and backs the file up first), and writes a `status-marks` layout built from your Herdr's own main layout.
Your own layout stays as it was: ctrl-shift-l switches between them. `./install.sh --link` symlinks the mods instead,
for working on them; `./install.sh --uninstall` takes them out again.

On macOS the ⌥ keys need Herdr's "Option as Alt" (`"option_as_alt": "on"` in `settings.json`), or ⌥A types å.
Bind other keys in `keys.json` if you'd rather keep Option for typing.

The mods run nothing and read no files outside Herdr.

## Checking a change

```sh
node preview/shots.mjs      # both packs in a throwaway Herdr window, light and dark
```

`preview/shots.mjs` runs `install.sh` against a separate Herdr window with its own home folder and herdr-core, fills
it with made-up agents, runs `herdr-app check` on each mod, and saves the screenshots in `shots/`. On a Mac the window
never comes to the front or takes the keyboard (`preview/quiet.m`). Tested with Herdr 0.1.20.

MIT licence, except the notch, which is GPL-3.0 (it carries code from OpenBar).
