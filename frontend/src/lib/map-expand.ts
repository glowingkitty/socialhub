import { useEffect, useLayoutEffect, useRef } from "react";
import { easeInOut, fadeDuration, pageDuration, reducedMotion } from "./motion";

/**
 * Events/Spaces overview map ↔ full screen. The map wrapper keeps its place in the page
 * (no jump below it) while the map itself grows from that slot to the whole screen with
 * a clip-path reveal, and shrinks back the same way (reduced motion: a fade).
 */
export function useMapExpand(expanded: boolean, onCollapse: () => void, fade = false, inProfile = false) {
  const wrap = useRef<HTMLDivElement>(null);
  const first = useRef(true);
  const collapse = useRef(onCollapse);
  collapse.current = onCollapse;

  // Remember the collapsed height so the slot keeps its size while the map is full screen.
  useEffect(() => {
    const node = wrap.current;
    if (!node) return;
    const observer = new ResizeObserver(() => {
      if (!node.classList.contains("expanded") && !node.classList.contains("collapsing"))
        node.style.setProperty("--map-slot", `${node.getBoundingClientRect().height}px`);
    });
    observer.observe(node);
    return () => observer.disconnect();
  }, []);

  useLayoutEffect(() => {
    const node = wrap.current;
    const map = node?.querySelector<HTMLElement>(".map");
    if (first.current || !node || !map) {
      first.current = false;
      return;
    }
    const full = "inset(0px 0px 0px 0px)";
    const reduced = reducedMotion();
    if (inProfile) {
      if (expanded || !fade) {
        map.animate({ opacity: [0, 1] }, { duration: fadeDuration, easing: easeInOut });
      }
      return;
    }
    // No slot to grow from (People and Posts have no mini map): a fade in and out.
    if (fade) {
      if (expanded) {
        map.animate({ opacity: [0, 1] }, { duration: fadeDuration, easing: easeInOut });
        return;
      }
      node.classList.add("collapsing");
      const animation = map.animate({ opacity: [1, 0] }, { duration: reduced ? 1 : fadeDuration, easing: easeInOut });
      const done = () => node.classList.remove("collapsing");
      animation.finished.then(done, done);
      return;
    }
    if (!expanded && !reduced) node.classList.add("collapsing");
    const rect = node.getBoundingClientRect();
    const bounds = map.getBoundingClientRect();
    const slot = `inset(${Math.max(0, rect.top - bounds.top)}px ${Math.max(0, bounds.right - rect.right)}px ${Math.max(0, bounds.bottom - rect.bottom)}px ${Math.max(0, rect.left - bounds.left)}px)`;
    if (expanded) {
      map.animate(reduced ? { opacity: [0, 1] } : { clipPath: [slot, full] }, { duration: reduced ? fadeDuration : pageDuration, easing: easeInOut });
      return;
    }
    if (reduced) {
      map.animate({ opacity: [0, 1] }, { duration: fadeDuration, easing: easeInOut });
      return;
    }
    const animation = map.animate({ clipPath: [full, slot] }, { duration: pageDuration, easing: easeInOut });
    const done = () => node.classList.remove("collapsing");
    animation.finished.then(done, done);
  }, [expanded, fade, inProfile]);

  // Escape collapses the full-screen map.
  useEffect(() => {
    if (!expanded) return;
    const key = (event: KeyboardEvent) => {
      if (event.key !== "Escape" || document.querySelector("dialog[open], :popover-open")) return;
      if (inProfile) event.stopPropagation();
      collapse.current();
    };
    window.addEventListener("keydown", key, inProfile);
    return () => window.removeEventListener("keydown", key, inProfile);
  }, [expanded, inProfile]);

  return wrap;
}
