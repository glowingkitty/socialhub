import { startTransition, useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";

/**
 * A small windowing hook for long feeds (Posts list and grid). Every item keeps a cheap wrapper
 * in the DOM; only wrappers inside the scroll viewport plus an overscan buffer above and below
 * render their content. Items that rendered once remember their measured height
 * (ResizeObserver), so a wrapper that leaves the window keeps exactly its size and nothing
 * around it moves. Items that never rendered use the caller's estimate.
 *
 * Works for window scrolling and for a scrolling pane (the profile detail pane): the nearest
 * scrolling ancestor becomes the IntersectionObserver root.
 */
export interface Windowing {
  /** The callback ref for an item's wrapper (stable per id). */
  ref: (id: string) => (node: HTMLElement | null) => void;
  /** Whether the item renders its content. */
  shown: (id: string) => boolean;
  /** The last measured height of an item's wrapper while it was shown. */
  height: (id: string) => number | undefined;
  /** The width of a rendered item (for estimates of the ones not rendered yet). */
  width: () => number | undefined;
}

interface Options {
  /** Ids that always render (a deep-link target, the focused item, a just revealed item). */
  keep?: readonly (string | undefined)[];
  /** Changing it re-checks the window synchronously before paint (a map closed, a view switched). */
  syncKey?: unknown;
}

function scrollRootOf(node: Element): Element | null {
  for (let element = node.parentElement; element && element !== document.body && element !== document.documentElement; element = element.parentElement) {
    if (!/auto|scroll/.test(getComputedStyle(element).overflowY)) continue;
    if (element.scrollHeight > element.clientHeight + 1 || element.clientHeight <= window.innerHeight + 1) return element;
  }
  return null;
}

const overscanPx = () => Math.round(Math.max(800, window.innerHeight * 1.25));

export function useWindowing({ keep = [], syncKey }: Options = {}): Windowing {
  const [visible, setVisible] = useState<ReadonlySet<string>>(() => new Set());
  const [focused, setFocused] = useState<string | null>(null);
  const nodes = useRef(new Map<string, HTMLElement>());
  const ids = useRef(new WeakMap<Element, string>());
  const refs = useRef(new Map<string, (node: HTMLElement | null) => void>());
  const heights = useRef(new Map<string, number>());
  const itemWidth = useRef<number | undefined>(undefined);
  const unchecked = useRef(new Set<string>());
  const observers = useRef<{ io: IntersectionObserver; near: IntersectionObserver; ro: ResizeObserver; root: Element | null } | null>(null);

  // The wanted window, updated at once. Every state update carries all of it, so an urgent
  // update (posts coming near) also drops the posts that left meanwhile; otherwise removals
  // waiting in a transition that keeps being interrupted pile up while scrolling fast.
  const wanted = useRef(new Set<string>());
  const update = useCallback((changes: Map<string, boolean>, urgent = false) => {
    let changed = false;
    for (const [id, inside] of changes) {
      if (inside === wanted.current.has(id)) continue;
      changed = true;
      if (inside) wanted.current.add(id);
      else wanted.current.delete(id);
    }
    if (!changed) return;
    const next: ReadonlySet<string> = new Set(wanted.current);
    // Scrolling: cards mount in a transition, in small slices between frames (they render far
    // ahead of the viewport, so a short delay never shows). First paint and view changes: now.
    if (urgent) setVisible(next);
    else startTransition(() => setVisible(next));
  }, []);

  const observersFor = useCallback((node: Element) => {
    if (observers.current) return observers.current;
    const root = scrollRootOf(node);
    const margin = overscanPx();
    const io = new IntersectionObserver((entries) => {
      const changes = new Map<string, boolean>();
      for (const entry of entries) {
        const id = ids.current.get(entry.target);
        if (id !== undefined && nodes.current.get(id) === entry.target) changes.set(id, entry.isIntersecting);
      }
      update(changes);
    }, { root, rootMargin: `${margin}px 0px ${margin}px 0px` });
    // The inner half of the overscan: an item that gets this close (a fast fling, or a transition
    // still waiting) mounts at once.
    const near = new IntersectionObserver((entries) => {
      const changes = new Map<string, boolean>();
      for (const entry of entries) {
        const id = ids.current.get(entry.target);
        if (entry.isIntersecting && id !== undefined && nodes.current.get(id) === entry.target) changes.set(id, true);
      }
      update(changes, true);
    }, { root, rootMargin: `${Math.round(margin / 2)}px 0px ${Math.round(margin / 2)}px 0px` });
    const ro = new ResizeObserver((entries) => {
      for (const entry of entries) {
        const id = ids.current.get(entry.target);
        const element = entry.target as HTMLElement;
        if (id === undefined || element.dataset.windowed === "placeholder") continue;
        const height = entry.borderBoxSize?.[0]?.blockSize ?? element.getBoundingClientRect().height;
        if (height > 0) heights.current.set(id, height);
        const width = entry.borderBoxSize?.[0]?.inlineSize;
        if (width) itemWidth.current = width;
      }
    });
    observers.current = { io, near, ro, root };
    return observers.current;
  }, [update]);

  useEffect(() => () => {
    observers.current?.io.disconnect();
    observers.current?.near.disconnect();
    observers.current?.ro.disconnect();
    observers.current = null;
  }, []);

  const ref = useCallback((id: string) => {
    let callback = refs.current.get(id);
    if (callback) return callback;
    callback = (node: HTMLElement | null) => {
      const previous = nodes.current.get(id);
      if (previous && previous !== node) {
        observers.current?.io.unobserve(previous);
        observers.current?.near.unobserve(previous);
        observers.current?.ro.unobserve(previous);
        nodes.current.delete(id);
      }
      if (!node) return;
      nodes.current.set(id, node);
      ids.current.set(node, id);
      unchecked.current.add(id);
      const { io, near, ro } = observersFor(node);
      io.observe(node);
      near.observe(node);
      ro.observe(node);
    };
    refs.current.set(id, callback);
    return callback;
  }, [observersFor]);

  // Before paint: decide new wrappers (and all of them after a view change) synchronously, so a
  // first render, a closed map or a switched view never shows empty placeholders for a frame.
  const check = useCallback((all: boolean) => {
    const pending = all ? [...nodes.current.keys()] : [...unchecked.current];
    unchecked.current.clear();
    if (!pending.length) return;
    const root = observers.current?.root;
    const bounds = root ? root.getBoundingClientRect() : { top: 0, bottom: window.innerHeight };
    const margin = overscanPx();
    const changes = new Map<string, boolean>();
    for (const id of pending) {
      const node = nodes.current.get(id);
      if (!node) continue;
      const box = node.getBoundingClientRect();
      if (!box.width && !box.height) { changes.set(id, false); continue; }
      changes.set(id, box.bottom >= bounds.top - margin && box.top <= bounds.bottom + margin);
    }
    update(changes, true);
  }, [update]);
  useLayoutEffect(() => check(false));
  const firstSync = useRef(true);
  useLayoutEffect(() => {
    if (firstSync.current) { firstSync.current = false; return; }
    check(true);
  }, [syncKey, check]);

  // The item holding keyboard focus stays rendered while it scrolls away.
  useEffect(() => {
    const onFocus = (event: FocusEvent) => {
      const target = event.target instanceof Element ? event.target : null;
      let found: string | null = null;
      for (const [id, node] of nodes.current) if (target && node.contains(target)) { found = id; break; }
      setFocused(found);
    };
    document.addEventListener("focusin", onFocus);
    return () => document.removeEventListener("focusin", onFocus);
  }, []);

  const kept = new Set([...keep, focused].filter((id): id is string => !!id));
  return {
    ref,
    shown: (id) => visible.has(id) || kept.has(id),
    height: (id) => heights.current.get(id),
    width: () => itemWidth.current,
  };
}

const prefetched = new Set<string>();
/** Fetch and decode images ahead of scrolling (decoded off the main thread; data: URLs are already local). */
export function prefetchImages(urls: readonly (string | undefined)[]) {
  if (typeof Image === "undefined") return;
  for (const url of urls) {
    if (!url || prefetched.has(url) || /^data:/.test(url)) continue;
    if (prefetched.size > 400) prefetched.clear();
    prefetched.add(url);
    const image = new Image();
    image.decoding = "async";
    image.src = url;
    void image.decode?.().catch(() => {});
  }
}
