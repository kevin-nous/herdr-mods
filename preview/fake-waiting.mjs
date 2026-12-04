#!/usr/bin/env node
// A stand-in agent that waits on you until you type into it, for shots.mjs.
//   fake-waiting.mjs <status: blocked | done> <title> <screen text, "\n" for line breaks>
// It reports its state to Herdr with OSC 7501 (as fake-agent.mjs does). The first key it gets is
// the answer: it reports working and shows what it got, so the run-through moves on.
const [status, title, screen = ""] = process.argv.slice(2);
const out = process.stdout;
const report = (s) => out.write(`\x1b]7501;state=${s}:app=claude-code\x07`);
// Herdr shows "done" only for a turn that ended (working, then done) while nobody looked: reported alone it is idle
// (measured in Herdr 0.1.x).
if (status === "done") { report("working"); setTimeout(() => report("done"), 1000); } else report(status);
if (title) out.write(`\x1b]0;${title}\x07`);
out.write("\x1b[?25l");
let lines = screen.replaceAll("\\n", "\n").split("\n");
const draw = () => out.write("\x1b[H\x1b[2J" + lines.slice(-(out.rows || 40)).join("\r\n"));
draw();
out.on("resize", draw);
let answered = false;
process.stdin.setRawMode?.(true);
process.stdin.on("data", (d) => {
  if (answered) return;
  answered = true;
  report("working");
  lines = [...lines, "", `> ${JSON.stringify(d.toString())}`, "", "Thanks, on it."];
  draw();
});
setInterval(() => {}, 1 << 30);
