import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";

/**
 * Draws only the rows of a long list that are on screen, plus about one screen above and below.
 * Like the chat (pages/use-chat-window.ts), but for a list inside a scrolling page: it starts with
 * the first rows and grows while scrolling. Rows left behind are replaced by an empty block of
 * exactly their measured height, so nothing moves and the page never gets shorter.
 *
 * Rows must keep their distance in their own padding (no gaps or margins between them) and carry
 * `data-row={index}`.
 */
export interface ListMemory { heights: Map<string, number>; seen: number }
const memories = new Map<string, ListMemory>();
/** What was seen of a list, kept while the app is open: coming back finds the same place. */
export function listMemory(key: string): ListMemory {
  const known = memories.get(key) ?? { heights: new Map(), seen: 0 };
  memories.delete(key);
  memories.set(key, known);
  if (memories.size > 24) memories.delete(memories.keys().next().value!);
  return known;
}

interface Range { start: number; end: number }
export interface ListWindow extends Range { ref: (node: HTMLElement | null) => void; before: number; after: number }

/** The rows to draw for a list whose top is `top` px below the screen's top (negative: scrolled past). */
export function rangeFor(heights: (index: number) => number, total: number, top: number, screen: number, margin: number): Range {
  let start = 0, y = top;
  while (start < total && y + heights(start) < -margin) y += heights(start++);
  let end = start;
  while (end < total && y <= screen + margin) y += heights(end++);
  // Scrolled far past the end of the list: its last row stays.
  if (start === total) start = Math.max(0, total - 1);
  return { start, end: Math.max(end, Math.min(total, start + 1)) };
}

function scrollerOf(node: Element): Element {
  for (let element = node.parentElement; element && element !== document.body; element = element.parentElement)
    if (/auto|scroll/.test(getComputedStyle(element).overflowY)) return element;
  return document.scrollingElement ?? document.documentElement;
}

export function useListWindow(ids: readonly string[], key: string, estimate: number): ListWindow {
  const list = useRef<HTMLElement | null>(null);
  const memory = listMemory(key);
  const total = ids.length;
  const height = (index: number) => memory.heights.get(ids[index]) ?? estimate;
  const first = () => rangeFor(height, total, 0, typeof window === "undefined" ? 800 : window.innerHeight, 0);
  const [state, setState] = useState(() => ({ key, ...first() }));
  // Another day or search starts at its top in the same render.
  const range = state.key === key ? { start: Math.min(state.start, Math.max(0, total - 1)), end: Math.min(state.end, total) } : first();
  // The row at the top of the screen; it stays there when rows above it turn out taller or shorter.
  const anchor = useRef<{ id: string; top: number } | null>(null);

  const sum = (from: number, to: number) => { let y = 0; for (let index = from; index < to; index++) y += height(index); return y; };

  const update = (now: boolean) => {
    const node = list.current;
    if (!node || !node.offsetWidth) return;
    const screen = window.innerHeight;
    const top = node.getBoundingClientRect().top;
    const need = rangeFor(height, total, top, screen, screen / 2);
    let next = range;
    if (need.start < range.start || need.end > range.end || range.start < rangeFor(height, total, top, screen, screen * 1.5).start) {
      next = rangeFor(height, total, top, screen, screen);
      // The row with the keyboard's focus is never taken away.
      const focused = node.querySelector(":focus-visible")?.closest<HTMLElement>("[data-row]");
      if (focused) { const index = Number(focused.dataset.row); next = { start: Math.min(next.start, index), end: Math.max(next.end, index + 1) }; }
    }
    if (next.start === range.start && next.end === range.end) return;
    const rows = [...node.querySelectorAll<HTMLElement>("[data-row]")];
    const at = rows.find((row) => row.getBoundingClientRect().bottom > 0);
    anchor.current = at && top < 0 ? { id: ids[Number(at.dataset.row)], top: at.getBoundingClientRect().top } : null;
    const draw = () => setState({ key, ...next });
    // Nothing drawn where the screen is (a fast throw, coming back): before the next frame, not after it.
    const visible = rangeFor(height, total, top, screen, 0);
    if (now || visible.start < range.start || visible.end > range.end) { if (now) draw(); else flushSync(draw); }
    else draw();
  };
  const latest = useRef(update);
  latest.current = update;

  useLayoutEffect(() => {
    const node = list.current;
    if (!node) return;
    let taller = 0;
    for (const row of node.querySelectorAll<HTMLElement>("[data-row]")) {
      const id = ids[Number(row.dataset.row)];
      const measured = row.getBoundingClientRect().height;
      if (id === undefined || !measured) continue;
      if (Math.abs(measured - (memory.heights.get(id) ?? -1)) > .1) { memory.heights.set(id, measured); taller++; }
    }
    memory.seen = Math.max(memory.seen, range.end);
    const kept = anchor.current;
    anchor.current = null;
    if (kept) {
      const index = ids.indexOf(kept.id);
      const row = node.querySelector<HTMLElement>(`[data-row="${index}"]`);
      const moved = row ? row.getBoundingClientRect().top - kept.top : 0;
      if (Math.abs(moved) > 1) scrollerOf(node).scrollTop += moved;
    }
    if (taller) latest.current(true);
  });

  const onScroll = useCallback(() => latest.current(false), []);
  useEffect(() => {
    const options = { capture: true, passive: true } as const;
    document.addEventListener("scroll", onScroll, options);
    window.addEventListener("resize", onScroll);
    return () => {
      document.removeEventListener("scroll", onScroll, options);
      window.removeEventListener("resize", onScroll);
    };
  }, [onScroll]);

  const ref = useCallback((node: HTMLElement | null) => { list.current = node; }, []);
  return { ...range, ref, before: sum(0, range.start), after: sum(range.end, Math.min(total, Math.max(range.end, memory.seen))) };
}
