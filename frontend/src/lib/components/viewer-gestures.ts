import { takePinchOpen } from "#lib/pinch-navigation";
import { pageZoomed } from "#lib/page-zoom";
import { useEffect, useRef, type PointerEvent } from "react";
import { easeInOut, reducedMotion, smallDuration } from "#lib/motion";

interface Point { x: number; y: number }
interface Transform extends Point { scale: number }
interface Gesture {
  start: Point;
  moved: boolean;
  pinched: boolean;
  zoom?: { start: number; scale: number; raw: number };
  axis?: "horizontal" | "vertical";
  /** The drag is pulling the viewer closed (it follows the finger; see `swipeToClose`). */
  dismissing?: boolean;
  /** Recent positions, for the release velocity. */
  samples: { x: number; y: number; time: number }[];
}

const resting: Transform = { x: 0, y: 0, scale: 1 };
const maximumZoom = 4;
// Pinching below fit closes the viewer, but only a pinch that started at fit: a zoomed photo
// pinched far in comes back to fit and stays open (web and Apple, ViewerZoom.afterPinch).
const dismissZoom = 0.85;
const doubleTapDelay = 240;
const clamp = (value: number, min: number, max: number) => Math.min(max, Math.max(min, value));
const distance = (a: Point, b: Point) => Math.hypot(a.x - b.x, a.y - b.y);
const midpoint = (a: Point, b: Point): Point => ({ x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 });

interface Actions {
  tap: () => void;
  close: () => void;
  previous?: () => void;
  next?: () => void;
  /** Past the last item (owner, 29 Nov 2026): close the viewer and show what follows in the list. */
  end?: () => void;
  navigationAllowed: boolean;
  scroll: { time: number; delta: number; used: boolean };
  /**
   * Swipe to close (owner, 3 Dec 2026; the post viewer): pulling past the first or the last item
   * and swiping from left to right follow the finger (the media moves and shrinks, the
   * background fades); letting go past `dismissDistance` of the screen or faster than
   * `dismissVelocity` closes, otherwise it springs back. A post's photos are on the same up/down
   * axis as the posts, so the left-to-right swipe never competes with browsing photos; it is off
   * while zoomed in (the drag pans), while pinching, and while the caption or the comments are
   * open (`navigationAllowed`). Apple: SocialHubKit ViewerDismiss.
   */
  swipeToClose?: boolean;
}

/** Share of the screen (height for up/down, width for left-to-right) past which a release closes. */
export const dismissDistance = 0.2;
/** px/ms towards closing: a quick flick closes from a shorter pull. */
export const dismissVelocity = 0.5;
const dismissMinimum = 24;

/** Whether letting go of a pull closes the viewer (Apple: ViewerDismiss.shouldClose). */
export function shouldDismiss(distance: number, extent: number, velocity: number) {
  if (distance <= 0 || velocity < -0.2) return false;
  return distance >= extent * dismissDistance || (velocity >= dismissVelocity && distance >= dismissMinimum);
}

/** How far a pull has gone (0–1): the media's scale and the background's opacity follow it. */
export function dismissProgress(distance: number, extent: number) {
  const progress = clamp(distance / Math.max(1, extent), 0, 1);
  return { progress, scale: 1 - progress * 0.2, backdrop: 1 - progress * 0.85 };
}

export function useViewerGestures(actions: Actions) {
  const stage = useRef<HTMLDivElement>(null);
  const reel = useRef<HTMLDivElement>(null);
  const slide = useRef<Animation | null>(null);
  const mediaSize = useRef({ width: 0, height: 0 });
  const transform = useRef<Transform>(resting);
  const pointers = useRef(new Map<number, Point>()).current;
  const gesture = useRef<Gesture | null>(null);
  const pendingTap = useRef<{ point: Point; timer: number } | null>(null);
  const scaleGesture = useRef<Transform>(resting);
  const wheelPinch = useRef({ time: -Infinity, raw: 1, start: 1 });
  const trackpadScale = useRef(1);
  const latest = useRef(actions);
  latest.current = actions;

  function slideTo(axis: "horizontal" | "vertical", distance: number) {
    if (reel.current) {
      reel.current.dataset.axis = axis;
      reel.current.style.transform = axis === "horizontal"
        ? `translate3d(${distance}px, 0, 0)`
        : `translate3d(0, ${distance}px, 0)`;
    }
  }

  function navigate(direction: number) {
    const current = latest.current;
    const change = direction < 0 ? current.previous : current.next;
    if (!change && direction > 0 && current.end && current.navigationAllowed && !slide.current) {
      current.end();
      return true;
    }
    const element = reel.current;
    if (!change || !current.navigationAllowed || !element || slide.current) return false;
    if (reducedMotion()) {
      change();
    } else {
      // The overlays (caption, buttons, labels) fade out with the slide; the next item fades them in.
      element.closest<HTMLElement>(".viewer-item")?.setAttribute("data-sliding", "");
      const size = element.offsetHeight;
      const from = element.style.transform || "translate3d(0, 0, 0)";
      slideTo("vertical", -direction * size);
      const animation = element.animate([{ transform: from }, { transform: element.style.transform }],
        { duration: smallDuration, easing: easeInOut });
      slide.current = animation;
      void animation.finished.then(() => { slide.current = null; change(); }, () => {});
    }
    return true;
  }

  /** The background's opacity while pulling (null: back to normal); the controls fade meanwhile. */
  function setBackdrop(value: number | null, phase: "drag" | "release" = "drag") {
    const dialog = stage.current?.closest<HTMLElement>("dialog");
    if (!dialog) return;
    if (value === null) {
      dialog.style.removeProperty("--viewer-backdrop");
      delete dialog.dataset.pull;
    } else {
      dialog.style.setProperty("--viewer-backdrop", String(value));
      dialog.dataset.pull = phase;
    }
  }

  /** Follow the finger while pulling the viewer closed. */
  function pull(x: number, y: number, distance: number, extent: number) {
    const { scale, backdrop } = dismissProgress(distance, extent);
    paint({ x, y, scale });
    setBackdrop(backdrop);
  }

  function paint(value: Transform, opacity = 1) {
    const element = stage.current;
    if (!element) return;
    element.style.setProperty("--viewer-x", `${value.x}px`);
    element.style.setProperty("--viewer-y", `${value.y}px`);
    element.style.setProperty("--viewer-scale", String(value.scale));
    element.style.setProperty("--viewer-opacity", String(opacity));
  }

  function apply(value: Transform) {
    const element = stage.current;
    if (!element) return;
    const { width: viewportWidth, height: viewportHeight } = element.getBoundingClientRect();
    const { width, height } = mediaSize.current;
    const fit = width && height ? Math.min(viewportWidth / width, viewportHeight / height) : 0;
    const x = Math.max(0, ((fit ? width * fit : viewportWidth) * value.scale - viewportWidth) / 2);
    const y = Math.max(0, ((fit ? height * fit : viewportHeight) * value.scale - viewportHeight) / 2);
    transform.current = { scale: value.scale, x: clamp(value.x, -x, x), y: clamp(value.y, -y, y) };
    element.dataset.zoom = String(Number(value.scale.toFixed(3)));
    paint(transform.current);
  }

  function zoomFrom(base: Transform, scale: number, from: Point, to = from) {
    const rect = stage.current?.getBoundingClientRect();
    if (!rect) return;
    const ratio = scale / base.scale;
    const centerX = rect.left + rect.width / 2;
    const centerY = rect.top + rect.height / 2;
    apply({
      scale,
      x: to.x - centerX - (from.x - centerX - base.x) * ratio,
      y: to.y - centerY - (from.y - centerY - base.y) * ratio,
    });
  }

  useEffect(() => {
    const element = stage.current;
    if (!element) return;
    const wheel = (event: WheelEvent) => {
      // A zoomed page gets every pinch back, so it can always be pinched out (page-zoom.ts).
      if (event.ctrlKey && pageZoomed()) return;
      if (!event.ctrlKey && !event.metaKey) {
        const { scroll, navigationAllowed } = latest.current;
        if (!navigationAllowed || transform.current.scale !== 1 || !event.deltaY) return;
        event.preventDefault();
        if (event.timeStamp - scroll.time > 180) { scroll.delta = 0; scroll.used = false; }
        scroll.time = event.timeStamp;
        if (scroll.used) return;
        const units = event.deltaMode === WheelEvent.DOM_DELTA_LINE ? 16 : 1;
        scroll.delta += event.deltaY * units;
        if (Math.abs(scroll.delta) >= 36) scroll.used = navigate(Math.sign(scroll.delta));
        return;
      }
      event.preventDefault();
      const multiplier = event.deltaMode === WheelEvent.DOM_DELTA_LINE ? 16 : 1;
      const wheel = wheelPinch.current;
      if (event.timeStamp - wheel.time > 180) wheel.raw = wheel.start = transform.current.scale;
      wheel.time = event.timeStamp;
      wheel.raw = Math.min(maximumZoom, wheel.raw * Math.exp(-event.deltaY * multiplier * 0.009));
      if (wheel.start <= 1 && wheel.raw <= dismissZoom) {
        latest.current.close();
        return;
      }
      zoomFrom(transform.current, clamp(wheel.raw, 1, maximumZoom), { x: event.clientX, y: event.clientY });
    };
    // Safari sends separate trackpad gesture events without a corresponding wheel event.
    let pageGesture = false;
    const gestureStart = (event: Event) => {
      pageGesture = pageZoomed();
      if (pageGesture) return;
      event.preventDefault();
      scaleGesture.current = transform.current;
      trackpadScale.current = transform.current.scale;
      element.dataset.dragging = "";
    };
    const gestureChange = (event: Event) => {
      if (pageGesture) return;
      event.preventDefault();
      const { scale, clientX, clientY } = event as MouseEvent & { scale: number };
      if (pointers.size === 2 || !Number.isFinite(scale)) return;
      trackpadScale.current = scaleGesture.current.scale * scale;
      const bounds = element.getBoundingClientRect();
      zoomFrom(scaleGesture.current, clamp(trackpadScale.current, 1, maximumZoom),
        {
          x: Number.isFinite(clientX) ? clientX : bounds.left + bounds.width / 2,
          y: Number.isFinite(clientY) ? clientY : bounds.top + bounds.height / 2,
        });
    };
    const gestureEnd = (event: Event) => {
      if (pageGesture) return;
      event.preventDefault();
      delete element.dataset.dragging;
      if (!pointers.size && scaleGesture.current.scale <= 1 && trackpadScale.current <= dismissZoom) latest.current.close();
    };
    const observer = new ResizeObserver(() => apply(transform.current));
    observer.observe(element);
    element.addEventListener("wheel", wheel, { passive: false });
    element.addEventListener("gesturestart", gestureStart, { passive: false });
    element.addEventListener("gesturechange", gestureChange, { passive: false });
    element.addEventListener("gestureend", gestureEnd, { passive: false });
    return () => {
      observer.disconnect();
      element.removeEventListener("wheel", wheel);
      element.removeEventListener("gesturestart", gestureStart);
      element.removeEventListener("gesturechange", gestureChange);
      element.removeEventListener("gestureend", gestureEnd);
      window.clearTimeout(pendingTap.current?.timer);
      slide.current?.cancel();
    };
  }, []);

  function onPointerDown(event: PointerEvent<HTMLDivElement>) {
    if (event.button !== 0 || pointers.size >= 2 || slide.current) return;
    const point = { x: event.clientX, y: event.clientY };
    event.currentTarget.setPointerCapture(event.pointerId);
    event.currentTarget.dataset.dragging = "";
    pointers.set(event.pointerId, point);
    if (pointers.size === 1) gesture.current = { start: point, moved: false, pinched: false, samples: [{ ...point, time: event.timeStamp }] };
    else if (gesture.current) {
      gesture.current.pinched = true;
      slideTo(gesture.current.axis ?? "vertical", 0);
      const [a, b] = pointers.values();
      const start = Math.max(1, distance(a!, b!));
      const scale = transform.current.scale;
      gesture.current.zoom = { start, scale, raw: scale };
      window.clearTimeout(pendingTap.current?.timer);
      pendingTap.current = null;
    }
  }

  function onPointerMove(event: PointerEvent<HTMLDivElement>) {
    const previous = pointers.get(event.pointerId);
    if (!previous || !gesture.current) return;
    const next = { x: event.clientX, y: event.clientY };
    pointers.set(event.pointerId, next);
    const active = gesture.current;
    const dx = next.x - active.start.x;
    const dy = next.y - active.start.y;
    active.samples.push({ ...next, time: event.timeStamp });
    if (active.samples.length > 6) active.samples.shift();
    active.moved ||= Math.hypot(dx, dy) > 9;
    if (active.moved && pendingTap.current) {
      window.clearTimeout(pendingTap.current.timer);
      pendingTap.current = null;
    }
    if (pointers.size === 2 && active.zoom) {
      if (active.dismissing) { active.dismissing = false; setBackdrop(null); }
      const other = [...pointers].find(([id]) => id !== event.pointerId)![1];
      active.zoom.raw = active.zoom.scale * distance(next, other) / active.zoom.start;
      const scale = clamp(active.zoom.raw, 1, maximumZoom);
      zoomFrom(transform.current, scale, midpoint(previous, other), midpoint(next, other));
      return;
    }
    if (transform.current.scale > 1) {
      apply({
        scale: transform.current.scale,
        x: transform.current.x + next.x - previous.x,
        y: transform.current.y + next.y - previous.y,
      });
      return;
    }
    if (!active.moved || active.pinched) return;
    // One swipe axis: only up and down move between items; a sideways drag does nothing
    // (with `swipeToClose`, a drag to the right pulls the viewer closed).
    active.axis ??= Math.abs(dx) > Math.abs(dy) ? "horizontal" : "vertical";
    const current = latest.current;
    const size = event.currentTarget.getBoundingClientRect();
    if (active.axis === "horizontal") {
      if (current.swipeToClose && current.navigationAllowed && dx > 0) {
        active.dismissing = true;
        pull(dx, dy * 0.5, dx, size.width);
      } else if (active.dismissing) {
        active.dismissing = false;
        setBackdrop(null);
        paint(transform.current);
      }
      return;
    }
    const displacement = dy;
    if (!current.navigationAllowed) return;
    const canMove = displacement < 0 ? current.next : current.previous;
    if (current.swipeToClose) {
      // Past the first or the last item the drag pulls the viewer closed instead of sliding.
      if (canMove) {
        if (active.dismissing) { active.dismissing = false; setBackdrop(null); paint(transform.current); }
        slideTo("vertical", displacement);
      } else {
        slideTo("vertical", 0);
        active.dismissing = true;
        pull(dx * 0.5, dy, Math.abs(dy), size.height);
      }
    } else if (canMove) {
      slideTo("vertical", displacement);
    } else if (dy > 0 || current.end) {
      const progress = clamp(Math.abs(dy) / event.currentTarget.clientHeight, 0, 1);
      paint({ x: 0, y: dy * 0.72, scale: 1 - progress * 0.18 }, 1 - progress * 0.5);
    }
  }

  function recognizeTap(point: Point) {
    const first = pendingTap.current;
    if (first && distance(first.point, point) < 34) {
      window.clearTimeout(first.timer);
      pendingTap.current = null;
      zoomFrom(transform.current, transform.current.scale > 1 ? 1 : 2.5, point);
    } else {
      if (first) {
        window.clearTimeout(first.timer);
        latest.current.tap();
      }
      pendingTap.current = {
        point,
        timer: window.setTimeout(() => {
          pendingTap.current = null;
          latest.current.tap();
        }, doubleTapDelay),
      };
    }
  }

  function finish(event: PointerEvent<HTMLDivElement>) {
    if (!pointers.delete(event.pointerId)) return;
    if (event.type === "pointerup" && gesture.current?.zoom && gesture.current.zoom.scale <= 1 && gesture.current.zoom.raw <= dismissZoom) {
      gesture.current = null;
      pointers.clear();
      latest.current.close();
      return;
    }
    if (pointers.size) return;
    delete event.currentTarget.dataset.dragging;
    const active = gesture.current;
    gesture.current = null;
    const point = { x: event.clientX, y: event.clientY };
    if (!active || event.type !== "pointerup" || active.pinched) {
      if (active?.dismissing) setBackdrop(null);
      paint(transform.current);
      slideTo(active?.axis ?? "vertical", 0);
      return;
    }
    if (!active.moved) {
      recognizeTap(point);
      return;
    }
    if (transform.current.scale === 1 && active.dismissing) {
      release(active, point, event.currentTarget);
      return;
    }
    if (transform.current.scale === 1) {
      const dy = point.y - active.start.y;
      if (active.axis === "vertical" && Math.abs(dy) > 60 && navigate(dy < 0 ? 1 : -1)) return;
      if (!latest.current.swipeToClose && active.axis === "vertical" && dy > 80 && !latest.current.previous && latest.current.navigationAllowed) {
        latest.current.close();
        return;
      }
    }
    slideTo(active.axis ?? "vertical", 0);
    paint(transform.current);
  }

  /** Letting go of a pull: close (the media carries on and fades with the background) or spring back. */
  function release(active: Gesture, point: Point, element: HTMLElement) {
    const size = element.getBoundingClientRect();
    const horizontal = active.axis === "horizontal";
    const extent = horizontal ? size.width : size.height;
    const dx = point.x - active.start.x;
    const dy = point.y - active.start.y;
    const direction = horizontal ? 1 : Math.sign(dy) || 1;
    const distance = horizontal ? dx : dy * direction;
    // Velocity over the last few moves, towards closing.
    const first = active.samples[0];
    const last = active.samples.at(-1)!;
    const elapsed = Math.max(1, last.time - first.time);
    const velocity = (horizontal ? last.x - first.x : (last.y - first.y) * direction) / elapsed;
    const current = latest.current;
    if (current.navigationAllowed && shouldDismiss(distance, extent, velocity)) {
      // The media carries on the way it was pulled (the stage's eased transition) while the
      // viewer fades; past the last item `end` also lets the list show what follows.
      if (!reducedMotion()) {
        paint({
          x: horizontal ? Math.max(0, dx) + extent * 0.35 : dx * 0.5,
          y: horizontal ? dy * 0.5 : dy + direction * extent * 0.35,
          scale: 0.78,
        });
      }
      setBackdrop(0, "release");
      if (!horizontal && direction < 0 && current.end) current.end();
      else current.close();
      return;
    }
    // Springs back into place (the stage's transition); the background and controls return.
    setBackdrop(null);
    paint(transform.current);
    slideTo("vertical", 0);
  }

  return {
    stage,
    reel,
    navigate,
    stageHandlers: { onPointerDown, onPointerMove, onPointerUp: finish, onPointerCancel: finish, onLostPointerCapture: finish },
    setMediaSize(width: number, height: number) {
      mediaSize.current = { width, height };
      // Opened by a pinch (on a post or chat photo or video): start at that zoom, around the
      // fingers, so the pinch carries on in the viewer.
      const pinch = takePinchOpen();
      if (pinch && pinch.scale > 1) zoomFrom(resting, clamp(pinch.scale, 1, maximumZoom), { x: pinch.x, y: pinch.y });
      else apply(transform.current);
    },
  };
}
