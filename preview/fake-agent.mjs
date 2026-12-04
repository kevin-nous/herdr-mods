#!/usr/bin/env node
// A stand-in agent for shots.mjs: tells Herdr it is an agent in a given state, draws a fixed screen, and waits.
//   fake-agent.mjs <status> <title> <screen text, "\n" for line breaks>
// Herdr reads the state from OSC 7501 (as Command Center's scripts/preview/fake-agent.mjs does, github.com/digitaltracer/
// herdr-plugins at 1e89b62, MIT); the screen is what `hc read` returns.
// Status "none" reports no state: a live tab Herdr's agent list leaves out.
const [status, title, screen = ""] = process.argv.slice(2);
const out = process.stdout;
if (status !== "none") out.write(`\x1b]7501;state=${status}:app=claude-code\x07`);
out.write("\x1b[?25l");
if (title) out.write(`\x1b]0;${title}\x07`);
const draw = () => {
  const cols = out.columns || 100;
  const lines = screen.replaceAll("\\n", "\n").replaceAll("{rule}", "─".repeat(cols)).split("\n");
  out.write("\x1b[?7l\x1b[H\x1b[2J" + lines.slice(-(out.rows || 40)).join("\r\n"));
};
draw();
out.on("resize", draw);
setInterval(() => {}, 1 << 30);
