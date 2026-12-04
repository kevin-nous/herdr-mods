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
    // Herdr may drop an idle folder watch.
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
    // Sized for "100%" and the widest reset, "↻59m".
    const NAME = 56, PCT = 36, GAP = 6, RESET = 36, WIN = PCT + GAP + RESET, BETWEEN = 10;
    const cell = (w) => div().w(w).flex_none().whitespace_nowrap();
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
      return box.child(div().px(8).text_color(t.dim).child("No usage yet: the refresher hasn't run."));
    }
    return box.children((this.rows ?? []).map(line));
  }
}
