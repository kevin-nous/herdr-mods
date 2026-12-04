# Status marks

![Tabs with state marks](../shots/status-tabs-light.png)

Three clones of Herdr's own mods that put an agent's state where its logo was, the same way in all three places:

| Mark | State |
|---|---|
| spinner | working |
| ! on a tinted square | needs you |
| check | done |
| hollow ring | idle (or a state the mark doesn't know, so no agent shows blank) |

- **status-tabs**: the tab bar. Settled tabs go last, greyed, with 💤.
- **status-agents**: the Agents list, grouped by whose turn it is (Your turn, Waiting on model, Idle, Settled) or by
  space. Pin an agent to keep it on top; sub-agents sit under their parent. **⌥A** opens the same list as a pop-up,
  and a click there peeks at the agent without leaving your tab.
- **status-pane**: each pane's header: the mark, the pane's name and how long it's been in that state ("needs you ·
  4m"). The name is the terminal's `pane.name` label if something set one (`hc label <terminal> pane.name=...`), else
  its title.

A Claude Code session that hasn't reported to Herdr yet (shown as the plain `claude` program) gets the idle ring
rather than the Claude logo.

![The Agents list](../shots/status-agents-light.png)
![Pane headers](../shots/status-pane-light.png)

Install: `./install.sh status-marks`, then ctrl-shift-l to the `status-marks` layout (or `./install.sh --use
status-marks`). Keys in [keys.json](keys.json): ⌥A the Agents pop-up, ⌥O Files, ⌥G Changes, ⌥⇧S bring back the last
settled tab.
