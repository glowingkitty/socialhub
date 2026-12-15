import { easeInOut, easeOut, fadeDuration, freezeClone, pageDuration, reducedMotion, smallDuration, takeMotionHint } from "#lib/motion";
import { swipingBack } from "#lib/edge-swipe";
import {
  useCallback,
  useEffect,
  useLayoutEffect,
  useReducer,
  useRef,
} from "react";

/** Preserve mutable demo interaction state while React owns rendering. */
export function useMutableState<T extends object>(initialize: () => T): T {
  const [, render] = useReducer((revision: number) => revision + 1, 0);
  const instance = useRef<T | null>(null);
  if (!instance.current)
    instance.current = new Proxy(initialize(), {
      set(target, key, value) {
        if (!Object.is(Reflect.get(target, key), value)) {
          Reflect.set(target, key, value);
          render();
        }
        return true;
      },
    });
  return instance.current;
}
export const tick = () =>
  new Promise<void>((resolve) => queueMicrotask(resolve));
export function untrack<T>(read: () => T): T {
  return read();
}
export function useMount(effect: () => void | (() => void)) {
  useEffect(effect, []);
}
export function useUnmount(cleanup: () => void) {
  const latest = useRef(cleanup);
  useLayoutEffect(() => {
    latest.current = cleanup;
  });
  useEffect(() => () => latest.current(), []);
}

/** Off-screen distance to the right for a pane: fixed panes leave the viewport, in-flow panes move a little. */
function slideDistance(node: HTMLElement) {
  if (getComputedStyle(node).position !== "fixed") return "48px";
  const gap = Math.max(0, innerWidth - node.getBoundingClientRect().right);
  return `calc(100% + ${Math.round(gap)}px)`;
}

/**
 * Contextual pane motion (profiles, share, events, chats, saved contacts): opening slides
 * in from the right (phones: over the list; desktop: into the right panel), closing slides
 * back out to the right, replacing one pane with another crossfades. Save → saved profile
 * crossfades via a motion hint. Reduced motion uses short fades. Transform/opacity only.
 */
export function usePaneMotion(
  assign?: (node: HTMLElement | undefined) => void,
) {
  const assignment = useRef(assign);
  assignment.current = assign;
  const current = useRef<HTMLElement | null>(null);
  const closingDepth = useRef(0);
  return useCallback((node: HTMLElement | null) => {
    const old = current.current;
    const replacing = !!old && !!node && old !== node;
    // Swiped back (lib/edge-swipe.ts): the page is already out and the one behind in place.
    const swiped = swipingBack();
    if (old && old !== node && swiped) closingDepth.current = Number(old.dataset.panelDepth) || 1;
    if (old && old !== node && !swiped) {
      const distance = slideDistance(old);
      const clone = freezeClone(old);
      clone.scrollTop = old.scrollTop;
      const depth = Number(old.dataset.panelDepth) || 1;
      closingDepth.current = depth;
      const reduced = reducedMotion();
      // Keyed panes detach before the next ref is assigned. A child page slides over
      // its parent, and the parent stays in place until that slide is finished.
      queueMicrotask(() => {
        const pushing = Number(current.current?.dataset.panelDepth) > depth;
        if (pushing) clone.style.zIndex = "69";
        const animation = clone.animate(
          reduced || replacing
            ? [{ opacity: 1 }, { opacity: 0 }]
            : pushing
              ? [{ opacity: 1 }, { opacity: 1 }]
              : [{ transform: "translateX(0)" }, { transform: `translateX(${distance})` }],
          {
            duration: reduced ? fadeDuration : pageDuration,
            easing: easeInOut,
            fill: "forwards",
          },
        );
        animation.finished.then(() => clone.remove(), () => clone.remove());
        closingDepth.current = 0;
      });
    }
    current.current = node;
    assignment.current?.(node ?? undefined);
    if (node) {
      const crossfade = takeMotionHint() === "crossfade";
      // Bring the first messages into view early while the chat panel completes its slide.
      const opening = node.classList.contains("chat-pane")
        ? { duration: smallDuration, easing: easeOut }
        : { duration: pageDuration, easing: easeInOut };
      const returning = closingDepth.current > (Number(node.dataset.panelDepth) || 1);
      if (swiped) closingDepth.current = 0;
      const animation = swiped ? undefined : reducedMotion()
        ? node.animate([{ opacity: 0 }, { opacity: 1 }], { duration: fadeDuration, easing: easeInOut })
        : crossfade || replacing
          ? node.animate([{ opacity: 0 }, { opacity: 1 }], { duration: pageDuration, easing: easeInOut })
          : returning ? undefined : node.animate(
              [{ transform: `translateX(${slideDistance(node)})` }, { transform: "translateX(0)" }],
              opening,
            );
      // Geometry-dependent helpers (scroll-edge fades) re-measure once the pane is in place.
      animation?.finished.then(
        () => node.dispatchEvent(new Event("motionend")),
        () => undefined,
      );
    }
  }, []);
}
