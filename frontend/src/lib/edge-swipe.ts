/**
 * Interactive back swipe on phones and touch tablets in the phone layout (owner, 12 Dec 2026):
 * an edge swipe from the left drags the open detail page (`#context-pane`: a chat, a profile, a
 * post, event, space or project) out with the finger while the page behind it shows: the
 * section list, or a still copy of the previous page when the open one was opened from another
 * page. Released past half the width (or flicked), it goes back through the real history
 * (`closePanel`); otherwise it snaps back.
 *
 * Numbers are shared with the Apple app (`InteractivePop` in SocialHubKit, which uses the
 * system's screen-edge recognizer; edge-swipe back is an allowed platform difference). In a
 * Safari tab the browser's own edge swipe may take the touch first; it goes back through the
 * same history entry. The installed web app (PWA) has no browser gesture, so this one runs.
 */
import { closePanel } from "./panels";
import { reducedMotion } from "./motion";
import { paneBehind } from "./pane-snapshots";
import { DIM, EDGE, behindOffset, commits, progress, releaseVelocity } from "./edge-swipe-geometry";
export { DIM, EDGE, PARALLAX, behindOffset, commits, progress, releaseVelocity } from "./edge-swipe-geometry";

const appDepth = () => ((history.state as { appDepth?: number } | null)?.appDepth ?? 0);

/** Set while a swiped-out page closes: `usePaneMotion` then skips its slide (it's already out). */
let swipedOut = false;
export const swipingBack = () => swipedOut;

// Not in the chat split (iPad portrait, `#lib/chat-split`): the chat sits in a pane beside the list
// like the wide layout, which has no edge swipe either.
const phoneLayout = () => matchMedia("(max-width: 899px)").matches && !document.querySelector(".app-shell.chat-split");
const pane = () => document.getElementById("context-pane");
/** A dialog, sheet or viewer over the page owns the touch. */
const covered = () => !!document.querySelector('[aria-modal="true"], .media-viewer, [data-motion-clone]:not([data-edge-swipe])');

type Drag = {
  pane: HTMLElement; width: number; startX: number; startY: number; id: number;
  active: boolean; x: number; samples: { x: number; t: number }[];
  shade?: HTMLElement; behind?: HTMLElement;
};

export function installEdgeSwipeBack() {
  let drag: Drag | null = null;

  const layer = (d: Drag) => {
    const z = Number(getComputedStyle(d.pane).zIndex) || 70;
    const depth = appDepth();
    const snapshot = depth > 0 ? paneBehind(depth) : undefined;
    if (snapshot) {
      const behind = snapshot.node.cloneNode(true) as HTMLElement;
      Object.assign(behind.style, { position: "fixed", inset: "0", left: "0", top: "0", width: "100%", height: "100%", zIndex: String(z), pointerEvents: "none", willChange: "transform" });
      behind.inert = true;
      behind.setAttribute("aria-hidden", "true");
      behind.dataset.edgeSwipe = "behind";
      d.pane.before(behind);
      behind.scrollTop = snapshot.scrollTop;
      d.behind = behind;
    }
    const shade = document.createElement("div");
    shade.dataset.edgeSwipe = "shade";
    shade.setAttribute("aria-hidden", "true");
    Object.assign(shade.style, { position: "fixed", inset: "0", background: "#000", opacity: String(DIM), zIndex: String(z), pointerEvents: "none" });
    d.pane.before(shade);
    d.shade = shade;
    Object.assign(d.pane.style, { willChange: "transform", boxShadow: "-2px 0 12px rgb(0 0 0 / 0.18)" });
  };

  const render = (d: Drag) => {
    d.pane.style.transform = `translateX(${d.x}px)`;
    if (d.behind) d.behind.style.transform = `translateX(${behindOffset(d.x, d.width)}px)`;
    if (d.shade) d.shade.style.opacity = String(DIM * (1 - progress(d.x, d.width)));
  };

  const cleanup = (d: Drag) => {
    d.shade?.remove();
    d.behind?.remove();
    Object.assign(d.pane.style, { transform: "", willChange: "", boxShadow: "" });
  };

  const settle = (d: Drag, back: boolean) => {
    const duration = reducedMotion() ? 120 : 220;
    const target = back ? d.width : 0;
    const easing = back ? "cubic-bezier(0.2, 0, 0, 1)" : "cubic-bezier(0.3, 0.9, 0.3, 1)";
    const from = d.x;
    const animations = [
      d.pane.animate([{ transform: `translateX(${from}px)` }, { transform: `translateX(${target}px)` }], { duration, easing, fill: "forwards" }),
      d.behind?.animate([{ transform: `translateX(${behindOffset(from, d.width)}px)` }, { transform: `translateX(${behindOffset(target, d.width)}px)` }], { duration, easing, fill: "forwards" }),
      d.shade?.animate([{ opacity: DIM * (1 - progress(from, d.width)) }, { opacity: back ? 0 : DIM }], { duration, easing, fill: "forwards" }),
    ].filter((animation): animation is Animation => !!animation);
    void Promise.allSettled(animations.map((animation) => animation.finished)).then(async () => {
      if (!back) {
        cleanup(d);
        for (const animation of animations) animation.cancel();
        return;
      }
      swipedOut = true;
      await closePanel();
      // The page behind is in place now (the real one); the copies go a frame later.
      requestAnimationFrame(() => {
        swipedOut = false;
        cleanup(d);
        for (const animation of animations) animation.cancel();
      });
    });
  };

  const start = (event: TouchEvent) => {
    if (drag || event.touches.length !== 1 || !phoneLayout() || covered()) return;
    const touch = event.touches[0];
    const node = pane();
    if (!node || touch.clientX > EDGE) return;
    drag = { pane: node, width: node.getBoundingClientRect().width || innerWidth, startX: touch.clientX, startY: touch.clientY,
      id: touch.identifier, active: false, x: 0, samples: [{ x: touch.clientX, t: event.timeStamp }] };
  };

  const move = (event: TouchEvent) => {
    const d = drag;
    if (!d) return;
    const touch = [...event.changedTouches].find((entry) => entry.identifier === d.id);
    if (!touch) return;
    const dx = touch.clientX - d.startX;
    const dy = touch.clientY - d.startY;
    if (!d.active) {
      if (Math.hypot(dx, dy) < 8) return;
      // Mostly vertical, or to the left: the page scrolls as usual.
      if (dx <= 0 || Math.abs(dy) > dx) {
        drag = null;
        return;
      }
      d.active = true;
      layer(d);
    }
    if (event.cancelable) event.preventDefault();
    event.stopPropagation();
    d.x = Math.min(Math.max(dx, 0), d.width);
    d.samples.push({ x: touch.clientX, t: event.timeStamp });
    if (d.samples.length > 5) d.samples.shift();
    render(d);
  };

  const end = (event: TouchEvent) => {
    const d = drag;
    if (!d || ![...event.changedTouches].some((entry) => entry.identifier === d.id)) return;
    drag = null;
    if (!d.active) return;
    if (event.cancelable) event.preventDefault();
    event.stopPropagation();
    const velocity = releaseVelocity(d.samples, event.timeStamp);
    settle(d, event.type === "touchend" && commits(d.x, velocity, d.width));
  };

  // While the swipe runs, pointer-based gestures underneath (swipe-to-reply, row swipes) never see it.
  const swallow = (event: PointerEvent) => {
    if (drag?.active && event.pointerType === "touch") event.stopPropagation();
  };

  addEventListener("touchstart", start, { capture: true, passive: true });
  addEventListener("touchmove", move, { capture: true, passive: false });
  addEventListener("touchend", end, { capture: true, passive: false });
  addEventListener("touchcancel", end, { capture: true, passive: false });
  addEventListener("pointermove", swallow, { capture: true });
  addEventListener("pointerup", swallow, { capture: true });
}
