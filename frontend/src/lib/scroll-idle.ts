/**
 * Bars that hide while scrolling come back once scrolling stops: after `CHROME_IDLE_MS` without
 * any scroll movement (touch, mouse wheel, trackpad, keyboard or momentum), `onIdle` runs once.
 * Scroll events do not bubble, so one capturing listener on the document sees every scroller
 * (the page, panes, profiles, chat lists). The slide-in itself is CSS (`data-chrome-hidden`) and
 * already falls back to a plain fade under `prefers-reduced-motion`.
 */
export const CHROME_IDLE_MS = 2500;

export function watchScrollIdle(onIdle: () => void, ms = CHROME_IDLE_MS): () => void {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const arm = () => {
    if (timer !== undefined) clearTimeout(timer);
    timer = setTimeout(() => {
      timer = undefined;
      onIdle();
    }, ms);
  };
  const events = ["scroll", "wheel", "touchmove"] as const;
  for (const name of events) document.addEventListener(name, arm, { capture: true, passive: true });
  // Hiding is itself caused by a scroll, so the countdown starts right away.
  arm();
  return () => {
    if (timer !== undefined) clearTimeout(timer);
    for (const name of events) document.removeEventListener(name, arm, true);
  };
}
