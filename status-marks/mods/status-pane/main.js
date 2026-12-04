// A pane's header (a clone of Herdr's shipped `pane` mod): its state mark · its name · its state and for how long.
// Name: the terminal's `pane.name` label when something set one (`hc label`), else its title (Claude Code sets it to
// its session title), else the program's name. No folder.
// Props from the app: { pane, terminal }. Click: focus the pane.

import { View, div, svg, image } from "gpui-kit";
import { h_flex } from "gpui-base";
import { panes, terminals, props, run, theme } from "herdr";

function icon(p, size, color) {
  if (!p?.icon) return null;
  return p.tint ? svg(p.icon).size(size).flex_none().text_color(color) : image(p.icon).w(size).h(size).flex_none();
}

// An agent: one the app flags (it reported itself), or a Claude it has not heard from yet (no report, or started
// without its hooks), which the app shows as the plain `claude` program with the Claude logo. Either way it gets the
// state mark, never the logo.
const CLAUDE_ICON = "icons/claude.svg";
const isAgent = (program) => Boolean(program?.agent || program?.icon === CLAUDE_ICON);

// A state mark (the same function in status-tabs and status-agents): spinner working, ! needs you, check done; a small
// grey ring in a box of the same size when idle (or a status the mark does not know).
function mark(t, status, size = 14) {
  const box = h_flex().size(size).flex_none().items_center().justify_center();
  if (status === "working") return box.child(svg("mods/workspace-chrome/spinner.svg").size(size - 2).text_color(t.working).spin(900));
  if (status === "blocked") return box.rounded(4).bg(t.blocked + "26").text_size(10.5).font_bold().text_color(t.blocked).child("!");
  if (status === "done") return box.child(svg("mods/workspace-chrome/check.svg").size(size - 1).text_color(t.done));
  return box.child(div().size(size / 2).rounded(size / 4).border(1.5).border_color(t.idle ?? t.dim));
}

// Claude Code prefixes its title with a status glyph (✳, a spinner frame); drop it.
function clean(title) {
  return (title || "").replace(/^[^\p{L}\p{N}]+/u, "").trim();
}

function ago(ms) {
  if (!ms) return "";
  const m = Math.floor((Date.now() - ms) / 60000);
  if (m < 1) return "<1m";
  if (m < 60) return `${m}m`;
  const h = Math.floor(m / 60);
  return h < 24 ? `${h}h` : `${Math.floor(h / 24)}d`;
}

export default class Pane extends View {
  init(_props, cx) {
    this.hovered = false;
    // Only the "3m" text changes with time; once a minute is enough.
    cx.timer.every(60000, (cx) => cx.notify());
  }

  me() {
    return panes().find((p) => p.pane === props()?.pane);
  }

  // When this pane entered its current state. The core's status_ms when the
  // terminal list carries it; otherwise the moment this header saw the state
  // change. A state already set when the header loaded has no start: no duration.
  since(p) {
    const t = p.terminal ? terminals().find((x) => x.address === p.terminal) : null;
    if (t?.status_ms) return t.status_ms;
    if (!this.last) { this.last = { st: p.status, at: null }; return null; }
    if (this.last.st !== p.status) this.last = { st: p.status, at: Date.now() };
    return this.last.at;
  }

  button(t, id, icon, command, args) {
    return div()
      .id(id)
      .p(3)
      .rounded(4)
      .text_color(t.dim)
      .hover((s) => s.bg(t.hover).text_color(t.foreground))
      .on_click((_e, cx) => {
        cx.stop_propagation();
        run(command, args);
      })
      .child(svg(`mods/pane/${icon}.svg`).size(14));
  }

  render(cx) {
    const t = theme();
    const p = this.me();
    if (!p) return div();
    // `pane.name`: a terminal label any tool can set, e.g. a hook that names the pane after the work in it.
    const term = p.terminal ? terminals().find((x) => x.address === p.terminal) : null;
    const name = term?.labels?.["pane.name"] || clean(p.title) || p.program?.name || "shell";
    const st = p.status;
    const pic = isAgent(p.program) ? mark(t, st) : icon(p.program, 14, t.dim);
    const dur = ago(this.since(p));
    const pane = p.pane;
    const label = (text, color) => div().flex_none().text_size(11).text_color(color).child(text);
    return h_flex()
      .id(`pane-head-${pane}`)
      .size_full()
      .px(10)
      .gap(8)
      .items_center()
      .bg(t.background)
      .border_b(1)
      .border_color(t.border)
      .text_size(12)
      .on_hover((hovered, cx) => { this.hovered = hovered; cx.notify(); })
      .on_click(() => run("pane.focus", { pane }))
      .when(Boolean(pic), (el) => el.child(pic))
      .child(div().flex_shrink_1().min_w(0).truncate().font_medium().text_color(t.foreground).child(name))
      // The mark at the left already shows the state: here only the words and how long.
      .when(st === "working", el => el.child(label(dur ? `working ${dur}` : "working", t.working)))
      .when(st === "blocked", el => el.child(label(dur ? `needs you · ${dur}` : "needs you", t.blocked)))
      .when(st === "done", el => el.child(label(dur ? `done ${dur} ago` : "done", t.dim)))
      .child(div().flex_1())
      .when(this.hovered, el => el
        .child(this.button(t, `ph-r-${pane}`, "split-right", "pane.split", { direction: "right", pane }))
        .child(this.button(t, `ph-d-${pane}`, "split-down", "pane.split", { direction: "down", pane }))
        .child(this.button(t, `ph-z-${pane}`, p.zoomed ? "unzoom" : "zoom", "pane.zoom", { pane }))
        .child(this.button(t, `ph-x-${pane}`, "close", "pane.close", { pane })));
  }
}
