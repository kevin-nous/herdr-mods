// The run-through: ⌥E pops up the oldest agent that is asking for you, over the tab, in a dialog with a bar on top
// (its name, space, state badge, "4 of 14", Skip and End). Once you answer it (it stops waiting), the next one comes up
// by itself. ⌥E skips, ⌥⇧E ends, and the bar has Skip and End buttons. "All clear" at the end. Nothing starts by itself.
//
// Stepping is a stack of cards with no wait: the next pane opens at once under a top card, the top card swipes off to
// the left (SWIPE_MS) and the bar's name, badge and count slide in. The top card holds the keyboard until it is gone
// (GUARD_MS), so a key still being typed is dropped, never sent to the new pane; only then does the pane get the keys.
//
// Why a top card, not a preload: Herdr's overlays draw in the order they open, a dialog's terminal cannot move or fade,
// and only another dialog draws over a dialog (a window or popup draws under it). So the next pane opens as the step
// starts, under a frameless dialog that draws the outgoing pane's card: the pane's own first frame, blank for 25-50 ms
// while it redraws at the dialog's size, is hidden under the card. That dialog dims what is under it, so the next pane
// sits in shadow until the top card is gone.
//
// The list is Herdr's own blocked panes (the agents asking), oldest first, leaving out settled tabs.
//
// Four roles, one mod: ⌥E opens it (mod.open, mod.json's frameless overlay) as the launcher, which starts a run, or
// skips the shown pane when a run is on, and closes itself at once; props.role "bar" is the bar over the pane, in the
// dialog that holds the pane's terminal; "cover" is the top card over a new pane; "end" is the All clear card. Their
// shared state is shared "runthrough": { active, seen, pane (the shown pane dialog's id), cover (its top card's id,
// null once it is gone), terminal, start (its status when shown), herdr (Herdr's blocked panes as they were when the
// run started), from, guard and keys (what the preview checks) }. A copy whose dialog is no longer the shown pane or
// cover was stepped past, so its close() does nothing. Herdr's list is kept from the run's start: a done agent turns
// idle once looked at, and showing a pane shows its whole tab.

import { View, div } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { agents, spaces, machines, run, theme, props, shared, setShared, openOverlay, closeOverlay, nextCommand, fonts, checking, focused } from "herdr";
import { next, answered, herdrList, header, deck } from "./steps.js";

// The top card's swipe, and how long it holds the keyboard: the swipe plus a frame or two for the last one to draw.
const SWIPE_MS = 200;
const GUARD_MS = 240;
// After the top card closes, before the pane takes the keyboard: closing an overlay moves the keyboard.
const LAND_MS = 30;
// The bar's name, badge and count slide in this far, starting as the top card leaves.
const SLIDE_PX = 28;
const CLEAR_MS = 1400;
const UNKNOWN_MS = 3200;
const PANE = { kind: "dialog", modal: true, width: 0.9, height: 0.88 };
const END = { kind: "dialog", modal: true, width: 520, height: 300 };
const BAR_PX = 56;
const SERIFS = ["Iowan Old Style", "New York", "Charter", "Georgia"];
const ASKS = new Set(["ASKING", "QUESTION", "PERMISSION", "SIGN-IN"]);

const statusOf = (t) => agents().find((a) => a.address === t)?.status;
const state = () => shared("runthrough") ?? {};
const save = (patch) => setShared("runthrough", { ...state(), ...patch });
const OFF = { active: false, pane: null, cover: null, terminal: null, from: null, herdr: null };
// shared "runthrough" also keeps ending: the end card's id while it shows, so ⌥E closes it before a new run.

// The run ends: you go back to the space and tab you pressed ⌥E on (giving a pane the keyboard shows its own tab).
function stop() {
  const from = state().from;
  save(OFF);
  if (from?.space) run("space.select", { id: from.space });
  if (from?.tab) run("tab.select", { id: from.tab });
}
// The run's list: Herdr's blocked panes as they were when the run started.
const list = () => state().herdr ?? null;
// A new run's list: Herdr's blocked panes now.
function startList() {
  const settled = new Set(spaces().flatMap((s) => s.tabs).filter((c) => c.settled).map((c) => c.id));
  const ready = machines().every((m) => m.layout !== "loading");
  return herdrList(agents(), settled, ready);
}
// What a pane's bar (and the top card over the next one) shows for a terminal.
function face(terminal, seen) {
  const l = list();
  const r = (l?.rows ?? []).find((x) => x.terminal === terminal) ?? { terminal };
  return { title: r.tab || r.terminal || "", space: r.space ?? "", wants: r.wants ?? "", ...header(l, seen, statusOf, terminal) };
}

// One step: the shown pane and its top card close, the next pane opens with a top card over it, or the end card
// shows. The old ones close first: closing an overlay after the new top card took the keyboard takes it back.
function step() {
  const st = state();
  const seen = st.seen ?? [];
  const out = st.terminal ? face(st.terminal, seen)
    : { title: "Asking for you", space: deck(list(), statusOf), wants: "", badge: null, count: "" };
  const old = [st.pane, st.cover].filter(Boolean);
  save({ pane: null, cover: null });
  for (const id of old) closeOverlay(id);
  const s = next(list(), seen, statusOf);
  if (s.end) {
    const ending = openOverlay({ ...END, mod: "runthrough", props: { role: "end", end: s.end, shown: seen.length, herdr: list()?.source === "herdr" } });
    stop();
    save({ ending });
    return;
  }
  const terminal = s.row.terminal;
  const pane = openOverlay({ ...PANE, layout: { type: "column", children: [
    { type: "block", size: { px: BAR_PX }, content: { mod: "runthrough", props: { role: "bar", terminal } } },
    { type: "block", content: { terminal } },
  ] } });
  save({ active: true, seen: [...seen, terminal], pane, terminal, start: statusOf(terminal) ?? null, guard: null, keys: null });
  const cover = openOverlay({ ...PANE, frame: "none", mod: "runthrough", props: { role: "cover", pane, terminal, out } });
  save({ cover });
}

// Skip the pane a copy belongs to. A key can reach more than one copy (keys.json's mod:runthrough goes to the focused
// top card, ⌥E's mod.open to the launcher, a button to the bar): only the first steps, the rest see the pane changed.
// While a top card is up the skip is dropped like any other key: an ⌥E meant for the pane that just stepped on by
// itself would otherwise skip the next one unseen.
function skip(pane) {
  const st = state();
  if (pane && st.pane === pane && !st.cover) step();
}

function end() {
  const st = state();
  if (!st.active) return;
  stop();
  for (const id of [st.pane, st.cover]) if (id) closeOverlay(id);
}

export default class RunThrough extends View {
  init(_props, cx) {
    const p = props() ?? {};
    this.role = ["bar", "cover", "end"].includes(p.role) ? p.role : "launch";
    this.serif = SERIFS.find((f) => fonts().includes(f)) ?? "Georgia";
    if (checking()) { this.role = "end"; this.end = "clear"; return; }
    if (this.role === "launch") return this.launch();
    if (this.role === "end") {
      this.end = p.end;
      this.in = false;
      cx.timer.after(16, (cx) => { this.in = true; cx.notify(); });
      cx.timer.after(p.end === "unknown" ? UNKNOWN_MS : CLEAR_MS, () => {
        if (state().ending === p.overlay) save({ ending: null });
        closeOverlay(p.overlay);
      });
      return;
    }
    cx.spawn(async (cx) => {
      for (;;) {
        const c = (await nextCommand()).replace(/^runthrough\./, "");
        if (c === "skip") skip(this.paneId());
        else if (c === "end") end();
        cx.notify();
      }
    });
    if (this.role === "bar") return this.initBar(cx);
    this.initCover(p, cx);
  }

  // The pane dialog this copy belongs to.
  paneId() {
    return this.role === "bar" ? props().overlay : props().pane;
  }

  // ⌥E: a new run, or with a run on, skip the shown pane (dropped while its top card is up). The launcher, and an end
  // card still showing, close first: closing an overlay after the new top card took the keyboard takes it back.
  launch() {
    const st = state();
    closeOverlay(props().overlay);
    if (st.ending) { save({ ending: null }); closeOverlay(st.ending); }
    if (st.active && st.pane) return skip(st.pane);
    const f = focused();
    const l = startList();
    save({ ...OFF, from: { space: f?.space ?? null, tab: f?.tab ?? null }, herdr: l?.source === "herdr" ? l : null, seen: [] });
    step();
  }

  // The top card: it takes the keyboard, swipes off and closes after GUARD_MS; the bar then gives the pane the keys.
  initCover(p, cx) {
    this.handle = cx.focus_handle();
    this.handle.focus();
    this.gone = false;
    // A transition animates a later change, so the card first draws in place, then is sent off.
    cx.timer.after(16, (cx) => { this.gone = true; this.handle.focus(); cx.notify(); });
    // Whether the top card still has the keyboard halfway through, from its own focus handle (Herdr's focused() names
    // terminals only).
    cx.timer.after(GUARD_MS / 2, () => { if (state().cover === p.overlay) save({ guard: this.handle.is_focused() }); });
    cx.timer.after(GUARD_MS, () => {
      if (state().cover !== p.overlay) return;
      save({ cover: null });
      closeOverlay(p.overlay);
    });
  }

  initBar(cx) {
    this.in = false;
    cx.timer.after(SWIPE_MS / 4, (cx) => { this.in = true; cx.notify(); });
    // The pane lands: it gets the keyboard once the top card is gone, never before GUARD_MS, also when Esc closed the
    // card early. A dialog does not give its terminal the keyboard, and pane.focus focuses the terminal's own pane,
    // showing its tab under the dialog; stop() shows your tab again when the run ends. It runs after the card's close, which would otherwise take the keyboard back.
    cx.timer.after(GUARD_MS + LAND_MS, () => {
      if (state().pane === props().overlay) run("pane.focus", { terminal: props().terminal });
    });
    // Which terminal has the keyboard once the pane has landed, as Herdr reports it.
    cx.timer.after(GUARD_MS + 400, () => { if (state().pane === props().overlay) save({ keys: focused()?.terminal ?? null }); });
    cx.timer.every(300, () => {
      const st = state();
      if (!st.active || st.pane !== props().overlay || st.cover) return;
      if (answered(st.start, statusOf(props().terminal))) skip(props().overlay);
    });
  }

  // Esc or ✕ on a dialog, or the pane's terminal ending. The top card closing early (Esc) only ends the swipe: the
  // pane still gets the keys at GUARD_MS (initBar). The pane closing while it is the shown one ends the run. A copy
  // stepped past does nothing.
  async close() {
    if (checking()) return;
    const st = state();
    if (this.role === "cover" && st.cover === props().overlay) save({ cover: null });
    else if (this.role === "bar" && st.active && st.pane === props().overlay) end();
  }

  render() {
    const t = theme();
    if (this.role === "bar") return this.bar(t);
    if (this.role === "cover") return this.cover(t);
    if (this.role === "end") return this.endCard(t);
    return div();
  }

  badge(t, b) {
    if (!b) return null;
    const c = ASKS.has(b) ? t.blocked : b === "MERGE" ? t.accent : t.done;
    return div().flex_none().px(7).h(20).flex().items_center().rounded(5).bg(c + "1f").text_size(10.5).font_bold()
      .text_color(c).child(b);
  }

  // A pane's header: name, space, state badge, what it wants; on the right its place in the run. The bar and the top
  // card draw the same one, so the card leaving reads as the pane's own card.
  headline(t, f) {
    return h_flex().flex_1().min_w(0).gap(12).items_center()
      .child(div().w(3).h(28).rounded(2).bg(t.accent))
      .child(v_flex().flex_1().min_w(0).gap(1)
        .child(h_flex().gap(8).items_center()
          .child(div().font_family(this.serif).text_size(16).font_semibold().text_color(t.foreground).truncate().child(f.title))
          .child(div().text_size(12).text_color(t.muted).truncate().child(f.space))
          .when(Boolean(f.badge), (el) => el.child(this.badge(t, f.badge))))
        .when(Boolean(f.wants), (el) => el.child(div().text_size(12).text_color(t.muted).truncate().child(f.wants))))
      .when(Boolean(f.count), (el) => el.child(div().flex_none().text_size(13).font_semibold().text_color(t.foreground).child(f.count)));
  }

  // Skip and End. The top card draws them too, without clicks, so its header lines up with the bar under it.
  button(t, id, label, k, onClick) {
    return h_flex().id(id).flex_none().gap(6).px(10).h(30).items_center().rounded(7)
      .border_1().border_color(t.border).bg(t.surface)
      .when(Boolean(onClick), (el) => el.cursor_pointer().hover((s) => s.bg(t.hover))
        .on_mouse_down("left", (_e, cx) => cx.stop_propagation())
        .on_click(onClick))
      .child(div().text_size(12.5).font_semibold().text_color(t.foreground).child(label))
      .child(div().text_size(11).text_color(t.dim).child(k));
  }

  bar(t) {
    const st = state();
    const f = face(props()?.terminal, st.seen ?? []);
    return h_flex().id("runthrough-bar").size_full().px(14).gap(12).items_center().bg(t.chrome)
      .border_b(1).border_color(t.border)
      .child(h_flex().flex_1().min_w(0).relative().left(this.in ? 0 : SLIDE_PX).opacity(this.in ? 1 : 0)
        .transition("left", { duration: SWIPE_MS, easing: "ease-out" })
        .transition("opacity", { duration: SWIPE_MS, easing: "ease-out" })
        .child(this.headline(t, f)))
      .child(this.button(t, "runthrough-skip", "Skip", "⌥E", () => skip(props().overlay)))
      .child(this.button(t, "runthrough-end", "End", "⌥⇧E", () => end()));
  }

  // The outgoing pane's card, the size of the pane dialog: its bar over a blank terminal. It swipes off to the left.
  cover(t) {
    const f = props().out ?? {};
    const root = div().id("runthrough-cover").size_full().relative()
      .track_focus(this.handle)
      // Every key is dropped while the card is up: it is there so a key still being typed never lands in the new pane.
      // ⌥E (keys.json's mod:runthrough) still skips and ⌥⇧E still ends: those arrive as commands.
      .on_key_down((_e, cx) => cx.stop_propagation());
    return root.child(v_flex().absolute().top(0).left(this.gone ? -420 : 0).size_full().opacity(this.gone ? 0 : 1)
      .transition("left", { duration: SWIPE_MS, easing: "ease-in" })
      .transition("opacity", { duration: SWIPE_MS, easing: "linear" })
      .rounded(10).overflow_hidden().border_1().border_color(t.border).bg(t.background)
      .child(h_flex().flex_none().h(BAR_PX).px(14).gap(12).items_center().bg(t.chrome).border_b(1).border_color(t.border)
        .child(this.headline(t, f))
        .child(this.button(t, "runthrough-cover-skip", "Skip", "⌥E"))
        .child(this.button(t, "runthrough-cover-end", "End", "⌥⇧E"))));
  }

  // end "turns": no blocked pane is left ("clear" too, what `herdr-app check` draws). "unknown": Herdr has not listed its agents yet.
  endCard(t) {
    const p = props() ?? {};
    const end = this.end;
    const clear = end !== "unknown";
    const c = clear ? t.done : t.working;
    const words = clear ? (p.shown ? "No other pane is asking." :
      "No pane is asking.")
      : "Herdr has not listed every agent yet.";
    return v_flex().id("runthrough-end").size_full().bg(t.popover).p(24).items_center().justify_center()
      .child(v_flex().relative().left(this.in || checking() ? 0 : SLIDE_PX).opacity(this.in || checking() ? 1 : 0)
        .transition("left", { duration: SWIPE_MS, easing: "ease-out" })
        .transition("opacity", { duration: SWIPE_MS, easing: "ease-out" })
        .items_center().gap(10)
        .child(div().size(52).rounded(26).bg(c + "1f").flex().items_center().justify_center()
          .text_size(26).font_bold().text_color(c).child(clear ? "✓" : "?"))
        .child(div().font_family(this.serif).text_size(28).font_semibold().text_color(t.foreground)
          .child(clear ? "All clear" : "Can't tell"))
        .child(div().text_size(13).text_color(t.muted).child(words)));
  }
}
