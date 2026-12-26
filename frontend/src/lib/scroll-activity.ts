import { hasBlockingSurface } from "#lib/view-chrome";

/** Less than this is no scrolling: Safari's own bars changing size, a picture that finished loading. */
const START = 6;
/** Movement counts as finished after this long without any. */
const QUIET = 140;
/** Fresh input (wheel, key, finger) starts a movement within this time. */
const INPUT = 250;
/** Momentum may pause this long, on a busy phone too, and is still the same movement. */
const MOMENTUM = 1200;

/**
 * The one rule for every bar and round button: they leave while a person moves the page and come
 * back when it stands still. The position itself decides, never `scrollend` (older Safari has none,
 * and a busy page delays its events). The bounce past either end is no movement, and neither is a
 * page that moves by itself (restored position, content growing above).
 */
export function watchScrollActivity(scroller: HTMLElement | Window, onScroll: () => void, onIdle: () => void) {
  const inputTarget = scroller === window ? document : scroller;
  /** Without the bounce: iOS reports positions above the top and below the end. */
  const position = () => {
    const page = document.scrollingElement ?? document.documentElement;
    const [top, end] = scroller instanceof HTMLElement ? [scroller.scrollTop, scroller.scrollHeight - scroller.clientHeight]
      : [window.scrollY, page.scrollHeight - window.innerHeight];
    return Math.max(0, Math.min(top, Math.max(0, end)));
  };
  let touched: EventTarget | null = null;
  let dragging = false;
  let inputAt = -Infinity;
  let movedAt = -Infinity;
  let active = false;
  let last = position();
  let from = last;
  let steps = 0;
  let timer: ReturnType<typeof setTimeout> | undefined;
  let frame = 0;

  function show() {
    if (!active) return;
    active = false;
    onIdle();
  }
  function wait() {
    clearTimeout(timer);
    cancelAnimationFrame(frame);
    timer = setTimeout(() => {
      // A busy page delivers its scroll events late: look at the position itself before calling it still.
      const still = position();
      frame = requestAnimationFrame(() => {
        if (Math.abs(position() - still) >= 1) { wait(); return; }
        from = last = position();
        steps = 0;
        if (!touched) show();
      });
    }, QUIET);
  }
  function scroll() {
    const now = performance.now();
    const at = position();
    const step = at - last;
    if (!step) return;
    // Another direction starts its own count, so jitter back and forth never adds up.
    if (steps && step * (last - from) < 0) { from = last; steps = 0; }
    last = at;
    steps++;
    wait();
    const input = dragging || now - inputAt < INPUT;
    // Without fresh input only momentum goes on, and that comes in steps; one jump is the page's own doing.
    const mine = active || input || (now - movedAt < MOMENTUM && steps > 1);
    if (!mine) return;
    movedAt = now;
    if ((!active && Math.abs(at - from) < START) || hasBlockingSurface()) return;
    active = true;
    // Said at every step: the listener may have kept its bars at first (the pointer was on them, or the focus).
    onScroll();
  }
  function intent(event: Event) {
    const target = event.target;
    if (!(target instanceof Element) || hasBlockingSurface()) return;
    if (scroller === window && target.closest(".context-pane")) return;
    if (event instanceof WheelEvent && (!event.deltaY || event.ctrlKey || event.metaKey)) return;
    if (event instanceof KeyboardEvent && (
      !["ArrowUp", "ArrowDown", "PageUp", "PageDown", "Home", "End", " "].includes(event.key) ||
      target.closest("input, textarea, select, [contenteditable]") ||
      (event.key === " " && target.closest("button, a"))
    )) return;
    inputAt = performance.now();
    // As long as the finger is down the movement is its own, however slowly it goes.
    if (event.type === "touchmove") dragging = !!touched;
  }
  /** Pressing anywhere ends the momentum: what moves next (closing a post brings its card into view) is the app's own doing. */
  function press() {
    movedAt = -Infinity;
  }
  function release() {
    touched?.removeEventListener("touchend", touchEnd);
    touched?.removeEventListener("touchcancel", touchEnd);
    touched = null;
    dragging = false;
  }
  function touchStart(event: Event) {
    release();
    // A finger's last event goes to where it began, which a list may have taken out of the page since.
    touched = event.target;
    touched?.addEventListener("touchend", touchEnd, { passive: true });
    touched?.addEventListener("touchcancel", touchEnd, { passive: true });
  }
  function touchEnd(event: Event) {
    if (!touched || (event as TouchEvent).touches.length) return;
    if (dragging) inputAt = performance.now();
    release();
    wait();
  }
  const inputEvents = ["wheel", "keydown", "touchmove"] as const;
  const endEvents = ["touchend", "touchcancel"] as const;
  inputEvents.forEach((name) => inputTarget.addEventListener(name, intent, { capture: true, passive: true }));
  inputTarget.addEventListener("touchstart", touchStart, { capture: true, passive: true });
  endEvents.forEach((name) => document.addEventListener(name, touchEnd, { passive: true }));
  document.addEventListener("pointerdown", press, { capture: true, passive: true });
  scroller.addEventListener("scroll", scroll, { passive: true });
  return () => {
    clearTimeout(timer);
    cancelAnimationFrame(frame);
    release();
    inputEvents.forEach((name) => inputTarget.removeEventListener(name, intent, true));
    endEvents.forEach((name) => document.removeEventListener(name, touchEnd));
    inputTarget.removeEventListener("touchstart", touchStart, true);
    document.removeEventListener("pointerdown", press, true);
    scroller.removeEventListener("scroll", scroll);
    // Nobody is left to notice the standstill.
    show();
  };
}
