import { hasBlockingSurface } from "#lib/view-chrome";

/** Follow native scrollend, with a quiet-period fallback for older browsers and wheel input. */
export function watchScrollActivity(scroller: HTMLElement | Window, onScroll: () => void, onIdle: () => void) {
  const inputTarget = scroller === window ? document : scroller;
  const scrollEndTarget = scroller === window ? document : scroller;
  let touches = 0;
  let intentUntil = 0;
  let active = false;
  let settled = true;
  let timer: ReturnType<typeof setTimeout>;
  function restore() {
    if (!active || touches || !settled) return;
    active = false;
    onIdle();
  }
  function finish() {
    clearTimeout(timer);
    settled = true;
    restore();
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
    intentUntil = performance.now() + 250;
  }
  function touchStart(event: Event) {
    touches = (event as TouchEvent).touches.length;
  }
  function touchEnd(event: Event) {
    touches = (event as TouchEvent).touches.length;
    restore();
  }
  function scroll() {
    if (!active && performance.now() > intentUntil) return;
    if (hasBlockingSurface()) return;
    if (!active) {
      active = true;
      onScroll();
    }
    settled = false;
    clearTimeout(timer);
    timer = setTimeout(finish, 100);
  }
  const inputEvents = ["wheel", "keydown", "touchmove"] as const;
  const endEvents = ["touchend", "touchcancel"] as const;
  inputEvents.forEach((name) => inputTarget.addEventListener(name, intent, { capture: true, passive: true }));
  inputTarget.addEventListener("touchstart", touchStart, { passive: true });
  endEvents.forEach((name) => document.addEventListener(name, touchEnd, { passive: true }));
  scroller.addEventListener("scroll", scroll, { passive: true });
  scrollEndTarget.addEventListener("scrollend", finish);
  return () => {
    clearTimeout(timer);
    inputEvents.forEach((name) => inputTarget.removeEventListener(name, intent, true));
    endEvents.forEach((name) => document.removeEventListener(name, touchEnd));
    inputTarget.removeEventListener("touchstart", touchStart);
    scroller.removeEventListener("scroll", scroll);
    scrollEndTarget.removeEventListener("scrollend", finish);
  };
}
