import { panelDuration, reducedMotion } from "#lib/motion";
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

/** Pane entry/exit follows the original clip reveal on desktop and fade on phones. */
export function usePaneMotion(
  assign?: (node: HTMLElement | undefined) => void,
) {
  const assignment = useRef(assign);
  assignment.current = assign;
  const current = useRef<HTMLElement | null>(null);
  return useCallback((node: HTMLElement | null) => {
    const old = current.current;
    if (old && old !== node && !reducedMotion()) {
      const clone = old.cloneNode(true) as HTMLElement;
      const rect = old.getBoundingClientRect();
      Object.assign(clone.style, {
        position: "fixed",
        inset: "auto",
        left: `${rect.left}px`,
        top: `${rect.top}px`,
        width: `${rect.width}px`,
        height: `${rect.height}px`,
        margin: "0",
        pointerEvents: "none",
      });
      clone.inert = true;
      clone.setAttribute("aria-hidden", "true");
      document.body.append(clone);
      const desktop = matchMedia("(min-width:900px)").matches;
      const animation = clone.animate(
        desktop
          ? [
              { opacity: 1, clipPath: "inset(0 0 0 0% round 35px)" },
              { opacity: 0, clipPath: "inset(0 0 0 100% round 35px)" },
            ]
          : [{ opacity: 1 }, { opacity: 0 }],
        {
          duration: panelDuration,
          easing: "cubic-bezier(.215,.61,.355,1)",
          fill: "forwards",
        },
      );
      animation.finished.then(
        () => clone.remove(),
        () => clone.remove(),
      );
    }
    current.current = node;
    assignment.current?.(node ?? undefined);
    if (node && !reducedMotion()) {
      const desktop = matchMedia("(min-width:900px)").matches;
      node.animate(
        desktop
          ? [
              { opacity: 0, clipPath: "inset(0 0 0 100% round 35px)" },
              { opacity: 1, clipPath: "inset(0 0 0 0% round 35px)" },
            ]
          : [{ opacity: 0 }, { opacity: 1 }],
        { duration: panelDuration, easing: "cubic-bezier(.215,.61,.355,1)" },
      );
    }
  }, []);
}
