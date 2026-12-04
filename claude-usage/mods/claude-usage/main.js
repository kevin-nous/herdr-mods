// Claude usage under the sidebar: 5-hour and weekly use for each Claude Code login on this machine, from the files
// tools/claude-usage/refresh.py writes every 5 minutes to ~/.cache/claude-usage (index.json lists the accounts).
// A row fades when its figures are over 15 minutes old, and says why when the refresher recorded a failure.

import { View, div } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { home, layout, readTextFile, theme, watchFolder } from "herdr";
import { STALE_S, accounts, row, windowText, why } from "./rows.js";

const CACHE = `${home()}/.cache/claude-usage`;

function find(node, id) {
  if (node?.id === id) return node;
  for (const child of node?.children ?? []) {
    const found = find(child, id);
    if (found) return found;
  }
  return null;
}

const hhmm = (secs) => { const d = new Date(secs * 1000); return `${d.getHours()}:${String(d.getMinutes()).padStart(2, "0")}`; };

export default class ClaudeUsage extends View {
  init(_props, cx) {
    this.rows = null;
    cx.spawn(async (cx) => {
      await this.reload();
      cx.notify();
      for (;;) { await watchFolder(CACHE); await this.reload(); cx.notify(); }
    });
    // Countdowns and the stale mark, and a reload in case the folder watch missed a change.
    cx.timer.every(60000, (cx) => { this.reload().then(() => cx.notify()); });
  }

  async reload() {
    const list = accounts(await readTextFile(`${CACHE}/index.json`).catch(() => null));
    const rows = [];
    for (const a of list) rows.push(row(a.label, await readTextFile(`${CACHE}/${a.file}`).catch(() => null)));
    this.rows = rows;
  }

  render() {
    const t = theme();
    if ((find(layout(), "sidebar")?.size?.px ?? Infinity) < 160) return div().size_full().bg(t.chrome);
    const now = Date.now() / 1000;
    // Fixed cells that never wrap, sized for "100%" and the widest reset ("↻59m", "↻23h"). The name takes what is left.
    const NAME = 56, PCT = 36, GAP = 6, RESET = 36, WIN = PCT + GAP + RESET, BETWEEN = 10;
    const cell = (w) => div().w(w).flex_none().whitespace_nowrap();
    // Theme state colours, which every theme names: done (low), working (near), blocked (at the limit, and bold).
    const TONE = { low: t.done, near: t.working, full: t.blocked };
    const win = (w) => {
      const x = windowText(w, now);
      return h_flex().w(WIN).flex_none().gap(GAP).items_center()
        .child(cell(PCT).text_right().text_color(TONE[x.level] ?? t.dim).when(x.level === "full", el => el.font_weight(600)).child(x.pct))
        .child(cell(RESET).text_color(t.dim).child(x.reset));
    };
    const line = (a) => {
      const stale = a.at != null && now - a.at > STALE_S;
      const said = why(a, now, hhmm);
      return h_flex().id(`u-${a.name}`).h(20).px(8).gap(BETWEEN).items_center()
        .child(div().min_w(NAME).flex_1().whitespace_nowrap().truncate().text_color(t.muted).child(a.name))
        .when(Boolean(said), el => el.child(cell(2 * WIN + BETWEEN).overflow_hidden().text_color(t.dim).child(said))
          .tooltip(`${a.error}${a.errorAt ? ` (since ${hhmm(a.errorAt)})` : ""}${a.at ? `; last figures ${hhmm(a.at)}` : ""}`))
        .when(!said && !a.usage, el => el.child(cell(2 * WIN + BETWEEN).text_color(t.dim).child("no data")))
        .when(!said && Boolean(a.usage), el => el.child(win(a.usage.five_hour)).child(win(a.usage.seven_day)))
        .when(stale, el => el.opacity(0.5));
    };
    const box = v_flex().size_full().bg(t.chrome).border_t(1).border_color(t.border).px(8).pt(8).pb(4).text_size(12);
    if (this.rows && !this.rows.length) {
      return box.child(div().px(8).text_color(t.dim).child("No usage yet: the refresher has not written ~/.cache/claude-usage."));
    }
    // 5h is the left pair, 7d the right; a header line under the sidebar was noise.
    return box.children((this.rows ?? []).map(line));
  }
}
