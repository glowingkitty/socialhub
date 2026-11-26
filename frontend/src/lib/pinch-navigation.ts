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

function navigate(target: HTMLElement | null, scale: number) {
  if (!target?.isConnected) return false;
  if (scale >= outwardThreshold && target.matches(openSelector) && target instanceof HTMLButtonElement && !target.disabled) {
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
  let touch: { target: HTMLElement | null; start: number; scale: number } | null = null;
  let safari: { target: HTMLElement | null; scale: number } | null = null;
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
    touch = { target, start: span(a, b), scale: 1 };
  }, options);
  document.addEventListener("touchmove", (event) => {
    if (event.touches.length < 2) return;
    event.preventDefault();
    if (touch && event.touches.length === 2 && touch.start) {
      const [a, b] = Array.from(event.touches);
      touch.scale = span(a, b) / touch.start;
    }
  }, options);
  document.addEventListener("touchend", (event) => {
    if (!touch || event.touches.length >= 2) return;
    if (touch.target && (touch.scale >= outwardThreshold || touch.scale <= inwardThreshold)) {
      event.preventDefault();
      navigate(touch.target, touch.scale);
    }
    touch = null;
  }, options);
  document.addEventListener("touchcancel", () => { touch = null; }, { capture: true });

  document.addEventListener("gesturestart", (event) => {
    event.preventDefault();
    if (!touch) safari = { target: surface(event.target), scale: 1 };
  }, options);
  document.addEventListener("gesturechange", (event) => {
    event.preventDefault();
    if (safari) safari.scale = (event as Event & { scale: number }).scale;
  }, options);
  document.addEventListener("gestureend", (event) => {
    event.preventDefault();
    if (safari && !touch) navigate(safari.target, safari.scale);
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
    wheel.handled = navigate(target, wheel.scale);
  }, options);
}
