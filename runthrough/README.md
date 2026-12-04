# Run-through

![The run-through: the first of three asking agents, over the tab](../shots/runthrough-light.png)

**⌥E** opens the oldest agent that's asking for you (Herdr says it's blocked) in a dialog over your tab. The bar on top
names it, its space, an ASKING badge, what it wants and its place in the run. Type your answer straight into it: once
the agent starts working again, the next one swipes in. Agents in settled tabs are left out.

| Key | Does |
|---|---|
| ⌥E | Start a run; during a run, skip the shown agent |
| ⌥⇧E | End the run and go back to the tab you started from |

At the end you get "All clear", or "Can't tell" if Herdr hasn't listed every machine's agents yet.

![All clear](../shots/runthrough-end-light.png)

Details worth knowing:

- The list is fixed when you press ⌥E, oldest first, so an agent that changes state mid-run doesn't reshuffle it.
  One you answer elsewhere, or that ends, drops out.
- Between agents a card swipes off the outgoing pane and holds the keyboard for 240 ms, so a key you're still typing
  never lands in the next agent.
- It only reads Herdr's own agent list: no files, no programs, nothing on the network.

Install: `./install.sh runthrough`. The keys are in [keys.json](keys.json).
