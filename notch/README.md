# Herdr Notch

![Closed, and peeking at a new ask](../shots/notch-closed-light.png)
![Open: every agent, the ones asking for you first](../shots/notch-open-dark.png)

A small Mac app that shows your Herdr agents at the top of the screen while you're in another app: on the notch of a
MacBook's own screen, or as the same black island under the top edge of a screen without one.

- **Closed**, it shows a ! and how many agents are asking for you, or a turning ring and how many are working.
- **A new ask** widens it for a few seconds with the pane's name and what it asks. No sound, and it never takes the
  keyboard.
- **Open** (hover or click), it lists every agent on this Mac and on machines hc has added (tagged with the machine's
  name): asking for you, then working, then your turn (your own panes that finished), then idle. Your own panes (no
  parent) come before workers. An agent asking for you shows the whole command or question.
- **Open** on a card, or a click on a row, shows that pane in Herdr.
- It hides while Herdr is in front.

It reads everything from `hc events --json` and `hc machine ls`, and runs `herdr-app do pane.focus` (or
`terminal.peek` for a sub-agent without a pane) for Open. It changes nothing in Herdr, hc or Claude Code. This version
answers nothing: that comes next.

## Install

```sh
./install.sh notch          # from the repo's root: builds it, puts it in ~/Applications, starts it at login
./install.sh --uninstall    # takes it out again, with the mods
```

It needs Swift (Xcode or `xcode-select --install`), macOS 14 or later, and hc at `~/.local/bin/hc` (or set
`HERDR_NOTCH_HC`). Its log is `~/Library/Logs/herdr-notch.log`.

## Checking a change

```sh
cd notch
swift test                                              # the feed, the states and the order
swift run HerdrNotch --fixture preview/agents.jsonl     # the island with made-up agents instead of hc's
swift run HerdrNotch --fixture preview/agents.jsonl --shot ../shots/tmp   # closed, peek and open as PNGs, light and dark (shots/notch-*.png are crops of these)
```

## Licence

GPL-3.0-or-later (see [LICENSE](LICENSE)); the rest of herdr-mods is MIT. The island's outline, springs, colours and
tags are taken from [OpenBar](https://github.com/wrr-studio/OpenBar) (GPL-3.0), and the files that carry them keep
their copyright notices. This is not OpenBar and uses none of its names, marks, icons or bundle ids.
