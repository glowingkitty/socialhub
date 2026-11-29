/**
 * One behaviour for every overview map (People, Posts, Events, Spaces):
 * - "none": a still map (detail pages); a tap calls onTap.
 * - "cooperative": the mini map at the top of a list. Mouse drag pans; wheel and pinch zoom
 *   (no +/-). On touch screens one finger scrolls the page and two fingers move/zoom the
 *   map, so the map never traps page scrolling ("Use two fingers…" hint). A tap (not a
 *   drag) calls onTap, which expands it like the map button.
 * - "full": the expanded map: every gesture, +/- on the left, vertically centred in the
 *   usable area (map-controls.ts).
 * Size changes (mini ↔ full, side panel opening) never refit or change the zoom: a new zoom
 * would drop every loaded tile and flash an empty map. Leaflet is told the new size and
 * the view shifts so the places stay where they were on screen.
 */
import L from "leaflet";
import { centreZoomControl } from "./map-controls";
import "./map-mode.css";
import { pageZoomed } from "./page-zoom";

export type MapGestures = "none" | "cooperative" | "full";

export interface MapModeOptions {
  gestures: MapGestures;
  onTap?: () => void;
  /** The "Use two fingers to move the map" hint should show (true) or hide (false). */
  onHint?: (shown: boolean) => void;
  /** After Leaflet took a size change (e.g. render clusters for the new bounds). */
  onResize?: () => void;
}

// A one-finger move this far (px) is a page scroll attempt, not a tap: show the hint.
const HINT_DISTANCE = 12;
const HINT_MS = 1500;

/** Wires taps, cooperative touch and size changes once per map; returns the cleanup. */
export function attachMapMode(instance: L.Map, element: HTMLElement, get: () => MapModeOptions) {
  // Leaflet fires no click after a drag (and none for marker clicks), so this is a tap.
  // Only a real press that started on the map counts: Leaflet also turns Enter on the
  // focused map into a "click", and a press elsewhere (e.g. a closing panel's breadcrumb)
  // must never expand the map underneath.
  let pressedAt = -Infinity;
  const tap = (event: L.LeafletMouseEvent) => {
    const options = get();
    if (options.gestures === "full") return;
    if (event.originalEvent instanceof KeyboardEvent || performance.now() - pressedAt > 1000) return;
    pressedAt = -Infinity;
    options.onTap?.();
  };
  instance.on("click", tap);
  const wrapper = element.parentElement ?? element;
  const press = (event: PointerEvent) => {
    if (element.contains(event.target as Node)) pressedAt = performance.now();
  };
  element.addEventListener("pointerdown", press, { capture: true });
  // Mini map on a touch screen: one finger belongs to the page (no map drag); a second
  // finger goes to Leaflet's pinch handler, which also pans. The mouse still drags.
  const pointerDown = (event: PointerEvent) => {
    if (get().gestures !== "cooperative") return;
    if (event.pointerType === "touch") instance.dragging.disable();
    else instance.dragging.enable();
  };
  let start: { x: number; y: number } | null = null;
  let hintTimer = 0;
  const touchStart = (event: TouchEvent) => {
    start = get().gestures === "cooperative" && event.touches.length === 1 ? { x: event.touches[0].clientX, y: event.touches[0].clientY } : null;
  };
  const touchMove = (event: TouchEvent) => {
    if (!start || event.touches.length !== 1) return;
    // A tap's small wobble is not a scroll: no hint flashing over the map.
    const touch = event.touches[0];
    if (Math.hypot(touch.clientX - start.x, touch.clientY - start.y) < HINT_DISTANCE) return;
    start = null;
    get().onHint?.(true);
    clearTimeout(hintTimer);
    hintTimer = window.setTimeout(() => get().onHint?.(false), HINT_MS);
  };
  // A zoomed page: a two-finger pinch on the map zooms the page (back out), not the map, so
  // Leaflet's pinch handler (which cancels the touch) never sees it (page-zoom.ts).
  const pageZoom = (event: TouchEvent) => {
    if (event.touches.length >= 2 && pageZoomed()) event.stopPropagation();
  };
  wrapper.addEventListener("touchstart", pageZoom, { capture: true });
  wrapper.addEventListener("touchmove", pageZoom, { capture: true });
  wrapper.addEventListener("pointerdown", pointerDown, { capture: true });
  wrapper.addEventListener("touchstart", touchStart, { capture: true, passive: true });
  wrapper.addEventListener("touchmove", touchMove, { capture: true, passive: true });

  let last = element.getBoundingClientRect();
  const remember = () => {
    last = element.getBoundingClientRect();
  };
  const resize = new ResizeObserver(() => {
    const next = element.getBoundingClientRect();
    if (!next.width || !next.height) return;
    const visible = last.width > 0 && last.top >= 0 && last.left >= 0 && last.bottom <= innerHeight && last.right <= innerWidth;
    instance.invalidateSize({ pan: !visible, animate: false });
    if (visible && (next.top !== last.top || next.left !== last.left)) instance.panBy([next.left - last.left, next.top - last.top], { animate: false });
    last = next;
    get().onResize?.();
  });
  resize.observe(element);
  addEventListener("scroll", remember, { capture: true, passive: true });
  return () => {
    clearTimeout(hintTimer);
    instance.off("click", tap);
    element.removeEventListener("pointerdown", press, { capture: true });
    wrapper.removeEventListener("pointerdown", pointerDown, { capture: true });
    wrapper.removeEventListener("touchstart", touchStart, { capture: true });
    wrapper.removeEventListener("touchstart", pageZoom, { capture: true });
    wrapper.removeEventListener("touchmove", pageZoom, { capture: true });
    wrapper.removeEventListener("touchmove", touchMove, { capture: true });
    removeEventListener("scroll", remember, { capture: true });
    resize.disconnect();
  };
}

/**
 * Applies a mode's handlers and controls (call on every mode change); the same map
 * instance switches between mini and full, so expanding never reloads tiles.
 */
export function applyMapMode(instance: L.Map, element: HTMLElement, gestures: MapGestures, control: { current: L.Control.Zoom | null }) {
  const moving = gestures !== "none";
  for (const handler of [instance.dragging, instance.touchZoom, instance.scrollWheelZoom, instance.boxZoom, instance.keyboard])
    if (moving) handler.enable();
    else handler.disable();
  // A first tap on the mini map expands it; double-tap zoom belongs to the full map.
  if (gestures === "full") instance.doubleClickZoom.enable();
  else instance.doubleClickZoom.disable();
  control.current?.remove();
  control.current = gestures === "full" ? L.control.zoom({ position: "topleft" }).addTo(instance) : null;
  return gestures === "full" ? centreZoomControl(element) : () => {};
}
