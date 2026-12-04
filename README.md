# herdr-mods

Mods for [Herdr](https://herdr.dev), the desktop app for terminals and coding agents. Built for running many Claude Code
agents at once and answering them without hunting through tabs.

## Run-through: answer every agent that's asking, one after another

![The run-through showing the first of three agents asking](shots/runthrough-light.png)

Press **⌥E** and the oldest agent that's waiting on you opens over your tab, with a bar saying who it is, which space
it's in and where you are in the run ("1 of 3"). Answer it and the next one slides in by itself. ⌥E skips, ⌥⇧E ends,
and when nobody else is asking you get "All clear" and land back on the tab you started from.

No other Herdr mod steps through waiting agents like this: lists such as
[herdr-radar](https://github.com/hhdebb/herdr-radar) show you who's waiting, and you still go to each one.
More in [runthrough/](runthrough/README.md).

## The other packs

| Pack | What it does |
|---|---|
| [status-marks](status-marks/README.md) | Every agent's tab, row in the Agents list and pane header starts with its state: a spinner while working, a ! when it needs you, a check when done, a ring when idle. The Agents list groups by whose turn it is. |
| [claude-usage](claude-usage/README.md) | 5-hour and weekly Claude usage for each Claude Code login, under the sidebar, with its own refresher. Like [herdr-agent-usage](https://github.com/levi-qiao/herdr-agent-usage) but Claude-only, standard library only, and reading the sign-in Claude Code already keeps. |
| [ft-salmon](ft-salmon/README.md) | A warm, pink-newsprint light theme, with a terminal palette in the same tones. |

![The status marks, the usage panel and the ft-salmon theme together](shots/overview-light.png)
![The same in dark, with Herdr's graphite theme](shots/overview-dark.png)

## Install

```sh
git clone <this repo> herdr-mods && cd herdr-mods
./install.sh            # every pack; or name some: ./install.sh runthrough ft-salmon
./install.sh --use      # and switch to the status-marks layout and the ft-salmon light theme
```

Herdr must have run once (so `~/.config/herdr-app` exists), and the script needs `python3`. It copies each mod into
`~/.config/herdr-app/mods`, adds the packs' keys to your `keys.json` only where the key is free (it lists any it left
alone, and backs the file up first), and writes a `status-marks` layout built from your Herdr's own main layout.
Your own layout stays as it was: ctrl-shift-l switches between them. `./install.sh --link` symlinks the mods instead,
for working on them; `./install.sh --uninstall` takes them out again.

On macOS the ⌥ keys need Herdr's "Option as Alt" (`"option_as_alt": "on"` in `settings.json`), or ⌥E types é.
Bind other keys in `keys.json` if you'd rather keep Option for typing.

What the mods reach outside Herdr: claude-usage reads files in `~/.cache/claude-usage`, which its refresher writes
after calling Anthropic's usage endpoint with your Claude Code sign-in. The other mods run nothing and read no files.

## Checking a change

```sh
node --test                                          # the mods' pure logic
python3 -m unittest discover -s claude-usage/refresher
node preview/shots.mjs                               # every pack in a throwaway Herdr window, light and dark
```

`preview/shots.mjs` runs `install.sh` against a separate Herdr window with its own home folder and herdr-core, fills
it with made-up agents, runs `herdr-app check` on each mod, steps through a run-through, and saves the screenshots in
`shots/`. On a Mac the window never comes to the front or takes the keyboard (`preview/quiet.m`). Tested with Herdr
0.1.20.

MIT licence.
