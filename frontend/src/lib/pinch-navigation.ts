import { closePanel } from "./panels";

const outwardThreshold = 1.15;
const inwardThreshold = 0.85;
const viewer = ".media-viewer";
const openSelector = "[data-pinch-open]";
const expandSelector = "[data-pinch-expand]";
export const pinchExpandEvent = "socialhub:pinch-expand";
const closeSelector = "[data-pinch-close]";

function surface(target: EventTarget | null) {
  return target instanceof Element && !target.closest(viewer)
    ? target.closest<HTMLElement>(`${openSelector}, ${closeSelector}, ${expandSelector}`)
    : null;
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

export function installPinchNavigation() {
  const options = { capture: true, passive: false };
  let touch: { target: HTMLElement | null; start: number; scale: number; x: number; y: number } | null = null;
  let safari: { target: HTMLElement | null; scale: number; x: number; y: number } | null = null;
  let wheel = { target: null as HTMLElement | null, time: -Infinity, scale: 1, handled: false };

  document.addEventListener("touchstart", (event) => {
    if (event.touches.length < 2) return;
    event.preventDefault();
    if (event.touches.length !== 2) {
      touch = null;
      return;
    }
    const [a, b] = Array.from(event.touches);
    const first = surface(a.target);
    const second = surface(b.target);
    const pane = first?.closest<HTMLElement>(closeSelector);
    const target = first === second ? first : pane && pane === second?.closest(closeSelector) ? pane : null;
    touch = { target, start: span(a, b), scale: 1, x: (a.clientX + b.clientX) / 2, y: (a.clientY + b.clientY) / 2 };
  }, options);
  document.addEventListener("touchmove", (event) => {
    if (event.touches.length < 2) return;
    event.preventDefault();
    if (touch && event.touches.length === 2 && touch.start) {
      const [a, b] = Array.from(event.touches);
      touch.scale = span(a, b) / touch.start;
      touch.x = (a.clientX + b.clientX) / 2;
      touch.y = (a.clientY + b.clientY) / 2;
    }
  }, options);
  document.addEventListener("touchend", (event) => {
    if (!touch || event.touches.length >= 2) return;
    if (touch.target && (touch.scale >= outwardThreshold || touch.scale <= inwardThreshold)) {
      event.preventDefault();
      navigate(touch.target, touch.scale, touch);
    }
    touch = null;
  }, options);
  document.addEventListener("touchcancel", () => { touch = null; }, { capture: true });

  document.addEventListener("gesturestart", (event) => {
    event.preventDefault();
    const at = event as Event & { clientX?: number; clientY?: number };
    if (!touch) safari = { target: surface(event.target), scale: 1, x: at.clientX ?? NaN, y: at.clientY ?? NaN };
  }, options);
  document.addEventListener("gesturechange", (event) => {
    event.preventDefault();
    if (safari) safari.scale = (event as Event & { scale: number }).scale;
  }, options);
  document.addEventListener("gestureend", (event) => {
    event.preventDefault();
    if (safari && !touch) navigate(safari.target, safari.scale, Number.isFinite(safari.x) ? safari : undefined);
    safari = null;
  }, options);

  document.addEventListener("wheel", (event) => {
    if (!event.ctrlKey) return;
    event.preventDefault();
    const target = surface(event.target);
    if (event.timeStamp - wheel.time > 180 || (!wheel.handled && target !== wheel.target)) {
      wheel = { target, time: event.timeStamp, scale: 1, handled: false };
    }
    wheel.time = event.timeStamp;
    if (!target || wheel.handled) return;
    const units = event.deltaMode === WheelEvent.DOM_DELTA_LINE ? 16 : 1;
    wheel.scale *= Math.exp(-event.deltaY * units * 0.009);
    wheel.handled = navigate(target, wheel.scale, { x: event.clientX, y: event.clientY });
  }, options);
}
