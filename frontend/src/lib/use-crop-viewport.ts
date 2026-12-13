import { useLayoutEffect, useRef, useState, type PointerEvent } from "react";
import { transformCrop, type ViewportCrop, type ViewportPoint } from "./crop-viewport";

type Pointer = { position: ViewportPoint; start: ViewportPoint; began: number; tapped: boolean };
const center = { x: 0.5, y: 0.5 };
const distance = (a: ViewportPoint, b: ViewportPoint) => Math.hypot(a.x - b.x, a.y - b.y);
const midpoint = (a: ViewportPoint, b: ViewportPoint) => ({ x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 });
const position = (event: { clientX: number; clientY: number }) => ({ x: event.clientX, y: event.clientY });
const TAP_MS = 300;
const TAP_SLOP = 24;
type TrackpadGesture = Event & { clientX: number; clientY: number; scale: number };

export function useCropViewport(crop: ViewportCrop, enabled: boolean, onChange: (crop: ViewportCrop) => void) {
  const stage = useRef<HTMLDivElement>(null);
  const frame = useRef<HTMLDivElement>(null);
  const pointers = useRef(new Map<number, Pointer>());
  const lastTap = useRef<{ at: number; position: ViewportPoint; type: string } | null>(null);
  const latest = useRef(crop);
  const translateRef = useRef<(from: ViewportPoint, to: ViewportPoint, scale: number, elastic?: boolean) => void>(() => {});
  const [stretch, setStretch] = useState<ViewportCrop | null>(null);
  const [settling, setSettling] = useState(false);

  useLayoutEffect(() => { latest.current = crop; }, [crop]);

  function apply(from: ViewportPoint, to: ViewportPoint, scale: number, elastic = false) {
    if (!enabled || !Number.isFinite(scale) || scale <= 0) return;
    const result = transformCrop(latest.current, from, to, scale);
    latest.current = result.crop;
    setStretch(elastic && result.stretched && !matchMedia("(prefers-reduced-motion: reduce)").matches ? result.visual : null);
    onChange(result.crop);
  }

  function translate(from: ViewportPoint, to: ViewportPoint, scale: number, elastic = false) {
    const bounds = frame.current?.getBoundingClientRect();
    if (!bounds?.width || !bounds.height) return;
    const normalize = (p: ViewportPoint) => ({ x: (p.x - bounds.left) / bounds.width, y: (p.y - bounds.top) / bounds.height });
    apply(normalize(from), normalize(to), scale, elastic);
  }

  function toggle(at: ViewportPoint) {
    setSettling(true);
    const extent = Math.max(latest.current.width, latest.current.height);
    translate(at, at, extent >= 0.99 ? 2 : extent);
  }

  useLayoutEffect(() => { translateRef.current = translate; });

  useLayoutEffect(() => {
    const element = stage.current;
    if (!element || !enabled) return;
    let trackpad: { scale: number; position: ViewportPoint } | null = null;
    let wheelEnd: ReturnType<typeof setTimeout>;
    const settle = () => {
      if (pointers.current.size) return;
      setSettling(true);
      setStretch(null);
    };
    const wheel = (event: WheelEvent) => {
      event.preventDefault();
      event.stopPropagation();
      if (trackpad || pointers.current.size) return;
      const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? element.clientHeight : 1;
      const delta = Math.min(250, Math.max(-250, event.deltaY * unit));
      setSettling(false);
      translateRef.current(position(event), position(event), Math.exp(-delta / 400), true);
      clearTimeout(wheelEnd);
      wheelEnd = setTimeout(settle, 100);
    };
    const start = (event: Event) => {
      event.preventDefault();
      event.stopPropagation();
      clearTimeout(wheelEnd);
      trackpad = { scale: 1, position: position(event as TrackpadGesture) };
      setSettling(false);
    };
    const change = (event: Event) => {
      event.preventDefault();
      event.stopPropagation();
      if (!trackpad) return;
      const gesture = event as TrackpadGesture;
      translateRef.current(trackpad.position, position(gesture), gesture.scale / trackpad.scale, true);
      trackpad = { scale: gesture.scale, position: position(gesture) };
    };
    const end = (event: Event) => {
      event.preventDefault();
      event.stopPropagation();
      trackpad = null;
      settle();
    };
    element.addEventListener("wheel", wheel, { passive: false });
    // Safari trackpads can deliver native gesture events instead of Ctrl+wheel.
    element.addEventListener("gesturestart", start, { passive: false });
    element.addEventListener("gesturechange", change, { passive: false });
    element.addEventListener("gestureend", end, { passive: false });
    return () => {
      clearTimeout(wheelEnd);
      pointers.current.clear();
      lastTap.current = null;
      element.removeEventListener("wheel", wheel);
      element.removeEventListener("gesturestart", start);
      element.removeEventListener("gesturechange", change);
      element.removeEventListener("gestureend", end);
    };
  }, [enabled]);

  function down(event: PointerEvent<HTMLDivElement>) {
    if (!enabled || event.button !== 0) return;
    event.stopPropagation();
    if (pointers.current.size >= 2) return;
    event.currentTarget.setPointerCapture(event.pointerId);
    setSettling(false);
    const p = position(event);
    pointers.current.set(event.pointerId, { start: p, position: p, began: event.timeStamp, tapped: pointers.current.size === 0 });
    if (pointers.current.size === 2) {
      lastTap.current = null;
      for (const pointer of pointers.current.values()) pointer.tapped = false;
    }
  }

  function move(event: PointerEvent<HTMLDivElement>) {
    const pointer = pointers.current.get(event.pointerId);
    if (!enabled || !pointer) return;
    event.stopPropagation();
    const next = position(event);
    const other = [...pointers.current.values()].find((candidate) => candidate !== pointer);
    const previous = pointer.position;
    pointer.position = next;
    if (other) {
      const startGap = Math.max(1, distance(previous, other.position));
      const endGap = Math.max(1, distance(next, other.position));
      translate(midpoint(previous, other.position), midpoint(next, other.position), endGap / startGap, true);
      return;
    }
    if (pointer.tapped && distance(next, pointer.start) <= 4) return;
    translate(pointer.tapped ? pointer.start : previous, next, 1, true);
    pointer.tapped = false;
  }

  function end(event: PointerEvent<HTMLDivElement>) {
    const pointer = pointers.current.get(event.pointerId);
    if (!pointer) return;
    event.stopPropagation();
    pointers.current.delete(event.pointerId);
    if (pointers.current.size === 0) {
      setSettling(true);
      setStretch(null);
    }
    if (!enabled || event.type !== "pointerup" || !pointer.tapped || event.timeStamp - pointer.began > TAP_MS ||
        distance(pointer.start, position(event)) > 4) {
      lastTap.current = null;
      return;
    }
    const last = lastTap.current;
    const p = position(event);
    if (last && last.type === event.pointerType && event.timeStamp - last.at <= TAP_MS && distance(last.position, p) <= TAP_SLOP) {
      lastTap.current = null;
      toggle(p);
    } else lastTap.current = { at: event.timeStamp, position: p, type: event.pointerType };
  }

  return {
    stage, frame, settling, visual: enabled ? stretch ?? crop : crop,
    pan: (x: number, y: number) => { setSettling(false); apply(center, { x: 0.5 + x, y: 0.5 + y }, 1); },
    zoom: (scale: number) => { setSettling(false); apply(center, center, scale); },
    handlers: { onPointerDown: down, onPointerMove: move, onPointerUp: end, onPointerCancel: end, onLostPointerCapture: end },
  };
}

/** A compositor transform for an image element sized to the frame at rest. */
export function cropImageTransform(crop: ViewportCrop) {
  return `translate3d(${-100 * crop.x / crop.width}%, ${-100 * crop.y / crop.height}%, 0) scale(${1 / crop.width}, ${1 / crop.height})`;
}
