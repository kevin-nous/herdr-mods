# Herdr Notch

![Closed, and peeking at a new ask](../shots/notch-closed-light.png)
![Open: every agent, the ones asking for you first](../shots/notch-open-light.png)
![Answering from the island](../shots/notch-answering-light.png)

A small Mac app that shows your Herdr agents at the top of the screen while you're in another app: on the notch of a
MacBook's own screen, or as the same island under the top edge of a screen without one. It wears Herdr's own
theme, read from Herdr's settings, so it changes when you change Herdr's look; over a real notch the closed
island stays black to hide the camera.

- **Closed**, it shows a ! and how many agents are asking for you, or a turning ring and how many are working.
- **A new ask** widens it for a few seconds with the pane's name and what it asks. No sound, and it never takes the
  keyboard unless you click into a reply box.
- **Open** (hover or click), it lists every agent on this Mac and on machines hc has added (tagged with the machine's
  name): asking for you, then working, then your turn (your own panes that finished), then idle. Your own panes (no
  parent) come before workers. An agent asking for you shows the whole command or question.
- **Answer** on its card: the ask's own choices are buttons (the same ones, in the same order, as in the pane), and
  a box takes a typed reply: your own answer to a question, or "no, do this instead" to a permission. The answer goes
  into that pane through hc. Workers' asks are answered the same way; whoever answers first (you, or the agent that
  started the worker) wins.
- **Reply** to one of your own panes that has finished its turn: click its row for a message box (its arrow opens
  it in Herdr).
- **Watch live**: a click on a working or idle row, or the terminal button on any row, grows the island into that
  pane's terminal, live and in Herdr's colours, and your typing goes straight into it (Esc included). While you watch,
  the pane takes the island's size; it gets its own back when you leave with ctrl+\ or All agents, click outside, or
  bring Herdr to the front.
- **Open** on a card or in the live view shows that pane in Herdr.
- It hides while Herdr is in front.

It reads everything from `hc events --json`, `hc machine ls` and `hc read`, answers with `hc keys` and `hc send`, and
watches with `hc attach` (in [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), MIT), and
runs `herdr-app do pane.focus` (or `terminal.peek` for a sub-agent without a pane) for Open. It changes nothing in
Herdr, hc or Claude Code's settings.

Before any key goes in, it reads the pane again: if it's no longer waiting, or its status or the dialog on its screen
differs at all from the card you answered, it presses nothing and shows what the pane asks now. An ask it can't read
(a sign-in, a plan to approve, a list of tick boxes) has only Open.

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
swift run HerdrNotch --answer t7 2                   # answer a real waiting pane as a click would: a choice's number,
                                                    # or text for the reply box (--pause waits 4 s after reading it)
swift run HerdrNotch --live t7 "echo hi"            # watch a real pane live in a window, type the text, print the
                                                    # pane's screen and its size while attached and after
swift run HerdrNotch --fixture preview/agents.jsonl --shot ../shots/tmp   # closed, peek, open and answering as PNGs, light and dark (shots/notch-*.png are crops of these)
```

## Licence

GPL-3.0-or-later (see [LICENSE](LICENSE)); the rest of herdr-mods is MIT. The island's outline, springs, colours and
tags are taken from [OpenBar](https://github.com/wrr-studio/OpenBar) (GPL-3.0), and the files that carry them keep
their copyright notices. This is not OpenBar and uses none of its names, marks, icons or bundle ids.
