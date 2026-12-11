import { closePanel } from "./panels";
import { installPageZoomFlag, pageZoomed } from "./page-zoom";

const outwardThreshold = 1.15;
const inwardThreshold = 0.85;
const viewer = ".media-viewer";
const openSelector = "[data-pinch-open]";
const expandSelector = "[data-pinch-expand]";
export const pinchExpandEvent = "socialhub:pinch-expand";
const peopleSelector = "[data-people-density]";
export const peopleDensityEvent = "socialhub:people-density";
const closeSelector = "[data-pinch-close]";

function surface(target: EventTarget | null) {
  if (!(target instanceof Element) || target.closest(viewer)) return null;
  // A control has no pinch of its own, so it belongs to the pinch surface around it: a pin on a
  // mini map (Leaflet markers are role="button") still expands the map, and a pinch-in on a
  // detail pane closes it wherever the fingers land (the profile header, avatar and actions are
  // buttons). Apple attaches the pinch to the whole card, map and route the same way. Outside a
  // surface the pinch stays the browser's.
  return target.closest<HTMLElement>(`${openSelector}, ${closeSelector}, ${expandSelector}, ${peopleSelector}`);
}

/**
 * The pinch that just opened a media viewer: its scale and centre, so the viewer starts at that
 * zoom and the pinch carries on (posts and chats share it, `useViewerGestures`).
 */
let opened: { scale: number; x: number; y: number; time: number } | null = null;
export function takePinchOpen() {
  const value = opened && performance.now() - opened.time < 1500 ? opened : null;
  opened = null;
  return value;
}

function navigate(target: HTMLElement | null, scale: number, at?: { x: number; y: number }) {
  if (!target?.isConnected) return false;
  const grid = target.closest<HTMLElement>(peopleSelector);
  if (grid && (scale <= inwardThreshold || (scale >= outwardThreshold && grid.dataset.peopleDensity === "compact"))) {
    grid.dispatchEvent(new CustomEvent(peopleDensityEvent, { detail: scale <= inwardThreshold }));
    return true;
  }
  if (scale >= outwardThreshold && target.matches(openSelector) && target instanceof HTMLButtonElement && !target.disabled) {
    const box = target.getBoundingClientRect();
    opened = { scale, x: at?.x ?? box.left + box.width / 2, y: at?.y ?? box.top + box.height / 2, time: performance.now() };
    target.focus({ preventScroll: true });
    target.click();
    return true;
  }
  if (scale >= outwardThreshold && target.matches(expandSelector)) {
    target.dispatchEvent(new Event(pinchExpandEvent));
    return true;
  }
  if (scale <= inwardThreshold && target.closest(closeSelector)) {
    void closePanel();
    return true;
  }
  return false;
}

function span(a: Touch, b: Touch) {
  return Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY);
}

function inViewer(target: EventTarget | null) {
  return target instanceof Element && !!target.closest(viewer);
}

/** Only an open or expand surface (a media tile, a card, a mini map) takes a pinch-out from the page. */
function opens(target: HTMLElement | null) {
  return !!target?.matches(`${openSelector}, ${expandSelector}, [data-people-density="compact"]`);
}

function cancel(event: Event) {
  if (event.cancelable) event.preventDefault();
}

/**
 * Pinches on SocialHub content: a pinch-out on a pinch-open tile or card opens it, on a
 * minimized map expands it, and a pinch-in on a detail pane closes it. The browser's page zoom
 * is never blocked elsewhere: only the open/expand surfaces and the fullscreen viewer take a
 * pinch, a detail pane takes only an inward one (the page can't zoom out below 1 anyway), and
 * once the page is zoomed (`pageZoomed`) every pinch goes to the browser so it can always be
 * pinched back out (Marco, 29 Nov 2026).
 */
export function installPinchNavigation() {
  installPageZoomFlag();
  const options = { capture: true, passive: false };
  interface Pinch { target: HTMLElement | null; owned: boolean; scale: number; x: number; y: number }
  let touch: (Pinch & { start: number }) | null = null;
  let safari: Pinch | null = null;
  let wheel = { target: null as HTMLElement | null, time: -Infinity, scale: 1, handled: false };
  /** A detail pane claims a pinch once it clearly goes inward; outward is the browser's zoom. */
  const claimInward = (pinch: Pinch) => {
    if (!pinch.owned && pinch.target?.closest(`${closeSelector}, ${peopleSelector}`) && pinch.scale < 0.95) pinch.owned = true;
  };

  document.addEventListener("touchstart", (event) => {
    if (event.touches.length < 2) return;
    const fingers = Array.from(event.touches);
    if (pageZoomed()) {
      touch = null;
      return;
    }
    if (fingers.some((finger) => inViewer(finger.target))) {
      // The fullscreen viewer zooms its own media (useViewerGestures).
      cancel(event);
      touch = null;
      return;
    }
    if (event.touches.length !== 2) {
      if (touch?.owned) cancel(event);
      touch = null;
      return;
    }
    const [a, b] = fingers;
    const first = surface(a.target);
    const second = surface(b.target);
    const pane = first?.closest<HTMLElement>(closeSelector);
    const grid = first?.closest<HTMLElement>(peopleSelector);
    const target = first === second ? first
      : grid && grid === second?.closest(peopleSelector) ? grid
      : pane && pane === second?.closest(closeSelector) ? pane : null;
    touch = { target, owned: opens(target), start: span(a, b), scale: 1, x: (a.clientX + b.clientX) / 2, y: (a.clientY + b.clientY) / 2 };
    if (touch.owned) cancel(event);
  }, options);
  document.addEventListener("touchmove", (event) => {
    if (event.touches.length < 2) return;
    if (!touch) {
      if (!pageZoomed() && Array.from(event.touches).some((finger) => inViewer(finger.target))) cancel(event);
      return;
    }
    if (event.touches.length === 2 && touch.start) {
      const [a, b] = Array.from(event.touches);
      touch.scale = span(a, b) / touch.start;
      touch.x = (a.clientX + b.clientX) / 2;
      touch.y = (a.clientY + b.clientY) / 2;
      claimInward(touch);
    }
    if (touch.owned) cancel(event);
  }, options);
  document.addEventListener("touchend", (event) => {
    if (!touch || event.touches.length >= 2) return;
    if (touch.target && (touch.scale >= outwardThreshold || touch.scale <= inwardThreshold)) {
      if (touch.owned) cancel(event);
      if (navigate(touch.target, touch.scale, touch) && safari) safari.target = null;
    }
    touch = null;
  }, options);
  document.addEventListener("touchcancel", () => { touch = null; }, { capture: true });

  // Safari: trackpad pinches, and on iOS the gesture events that accompany a two-finger touch.
  document.addEventListener("gesturestart", (event) => {
    safari = null;
    if (pageZoomed()) return;
    if (inViewer(event.target)) {
      cancel(event);
      return;
    }
    const at = event as Event & { clientX?: number; clientY?: number };
    const target = touch ? touch.target : surface(event.target);
    safari = { target, owned: touch ? touch.owned : opens(target), scale: 1, x: at.clientX ?? NaN, y: at.clientY ?? NaN };
    if (safari.owned) cancel(event);
  }, options);
  document.addEventListener("gesturechange", (event) => {
    if (!safari) {
      if (!pageZoomed() && inViewer(event.target)) cancel(event);
      return;
    }
    safari.scale = (event as Event & { scale: number }).scale;
    if (touch?.owned) safari.owned = true;
    claimInward(safari);
    if (safari.owned) cancel(event);
  }, options);
  document.addEventListener("gestureend", (event) => {
    if (!safari) {
      if (!pageZoomed() && inViewer(event.target)) cancel(event);
      return;
    }
    if (safari.owned) cancel(event);
    if (!touch) navigate(safari.target, safari.scale, Number.isFinite(safari.x) ? safari : undefined);
    safari = null;
  }, options);

  // Chromium and Firefox: a trackpad pinch (or Ctrl + wheel) arrives as wheel events with ctrlKey.
  document.addEventListener("wheel", (event) => {
    if (!event.ctrlKey || pageZoomed()) return;
    if (inViewer(event.target)) {
      cancel(event);
      return;
    }
    const target = surface(event.target);
    if (event.timeStamp - wheel.time > 180 || (!wheel.handled && target !== wheel.target)) {
      wheel = { target, time: event.timeStamp, scale: 1, handled: false };
    }
    wheel.time = event.timeStamp;
    if (!target) return;
    // A pane takes only the inward direction; zooming in stays the browser's.
    if (!opens(target) && event.deltaY < 0) return;
    cancel(event);
    if (wheel.handled) return;
    const units = event.deltaMode === WheelEvent.DOM_DELTA_LINE ? 16 : 1;
    wheel.scale *= Math.exp(-event.deltaY * units * 0.009);
    wheel.handled = navigate(target, wheel.scale, { x: event.clientX, y: event.clientY });
  }, options);
}
