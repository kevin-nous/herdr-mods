// The ⌥E run-through's stepping, pure: everything it reads is passed in.
// list: what the run steps through, oldest first: Herdr's own blocked panes (herdrList: { source: "herdr", known,
// rows }), or null. seen: the terminals this run has shown or skipped. statusOf(t): Herdr's live agent status for a
// terminal ("working" | "blocked" | "done" | "idle"), or undefined when it lists no agent there.
// ⌥E steps through blocked panes only: a finished one waits on nobody.

// The rows still to show, in the list's order: not seen this run, and not answered since the run started (answered
// below: gone, working, or no longer blocked).
export function pending(list, seen, statusOf) {
  const done = new Set(seen);
  return (list?.rows ?? []).filter((r) => r.terminal && !done.has(r.terminal) && !answered(r.status, statusOf(r.terminal)));
}

// Herdr's blocked panes: the agents asking for you (blocked, not in a settled tab), least recently changed first
// (AgentInfo.seq: higher changed more recently). agents: Herdr's agents(); settled: the ids of settled tabs; ready: no
// machine's layout is still loading. known: Herdr has listed every machine's agents, and some (right after a start it
// lists none yet, or only this machine's, and an empty list then says nothing).
export function herdrList(agents, settled = new Set(), ready = true) {
  const rows = (agents ?? []).filter((a) => a.status === "blocked" && !settled.has(a.tab))
    .sort((a, b) => (a.seq ?? 0) - (b.seq ?? 0))
    .map((a) => ({ terminal: a.address, space: a.space_name ?? "", tab: a.tab_name ?? "", status: a.status,
      wants: "Herdr says it needs you.", badge: null }));
  return { source: "herdr", known: ready && (agents ?? []).length > 0, rows };
}

// A shown row's place in the run: { label: "Asking", n, of }, or null when the row is not on the list. seen includes
// the shown row; of counts the rows seen this run and the ones still pending.
export function partOf(list, seen, statusOf, terminal) {
  const row = (list?.rows ?? []).find((r) => r.terminal === terminal);
  if (!row) return null;
  const shown = new Set(seen);
  const n = list.rows.filter((r) => shown.has(r.terminal)).length;
  return { label: "Asking", n, of: n + pending(list, seen, statusOf).length };
}

// What a shown pane's header says: its state badge and its place in the run ("4 of 14").
export function header(list, seen, statusOf, terminal) {
  const part = partOf(list, seen, statusOf, terminal) ?? { label: "Asking", n: seen.length, of: seen.length };
  return { badge: part.label.toUpperCase(), count: `${part.n} of ${part.of}`, herdr: true };
}

// What the top card of a new run says before it is swiped off the first pane: the run's size, "3 asking".
export function deck(list, statusOf) {
  return `${pending(list, [], statusOf).length} asking`;
}

// What ⌥E (or a step) shows next: { row, left } (left: how many more after this one), or { end } when nothing is left.
// end: "turns" when the blocked panes are all seen or answered; "unknown" when Herdr has not listed its agents yet.
export function next(list, seen, statusOf) {
  const rows = pending(list, seen, statusOf);
  if (rows.length) return { row: rows[0], left: rows.length - 1 };
  return { end: list?.known ? "turns" : "unknown" };
}

// You answered the shown pane (it stopped waiting on you): it went to work, it stopped being blocked, or its agent
// is gone.
export function answered(startStatus, nowStatus) {
  if (nowStatus === undefined || nowStatus === null) return true;
  if (nowStatus === "working") return true;
  return startStatus === "blocked" && nowStatus !== "blocked";
}
