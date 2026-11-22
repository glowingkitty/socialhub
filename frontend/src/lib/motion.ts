/** Page transitions: ease-in-out (speeds up, then slows down), transform/opacity only. */
export const easeInOut = "cubic-bezier(0.65, 0, 0.35, 1)";
/** Continuing a finger movement: decelerate without overshoot. */
export const easeOut = "cubic-bezier(0.22, 1, 0.36, 1)";
export const pageDuration = 360;
export const smallDuration = 220;
export const fadeDuration = 200;
/** Contextual pane and the list narrowing beside it move together as one page transition. */
export const panelDuration = pageDuration;

export function reducedMotion() {
  return (
    typeof window !== "undefined" &&
    window.matchMedia("(prefers-reduced-motion: reduce)").matches
  );
}
export const sectionOrder = ["people", "posts", "events", "spaces", "chats"];
export function sectionDirection(from: string, to: string) {
  const a = sectionOrder.indexOf(from),
    b = sectionOrder.indexOf(to);
  return a < 0 || b < 0 || a === b ? 0 : b > a ? 1 : -1;
}

/**
 * One-shot hint for the next pane/section transition (e.g. Save → saved profile
 * should crossfade, not slide). Expires quickly so it never leaks into later navigation.
 */
let hint: { kind: "crossfade"; at: number } | null = null;
export function setMotionHint(kind: "crossfade") {
  hint = { kind, at: performance.now() };
}
export function peekMotionHint() {
  return hint && performance.now() - hint.at < 1200 ? hint.kind : null;
}
export function takeMotionHint() {
  const kind = peekMotionHint();
  hint = null;
  return kind;
}

/**
 * A non-interactive copy of a node that is about to leave, pinned to its current
 * box so it can animate out (or stay underneath) after React removes the original.
 */
export function freezeClone(node: HTMLElement, parent: Element = document.body, before: Node | null = null) {
  const rect = node.getBoundingClientRect();
  const clone = node.cloneNode(true) as HTMLElement;
  for (const element of [clone, ...clone.querySelectorAll<HTMLElement>("[id]")]) element.removeAttribute("id");
  // Images are already cached: decode them synchronously so the copy never flashes empty tiles.
  for (const image of clone.querySelectorAll("img")) {
    image.loading = "eager";
    image.decoding = "sync";
  }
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
  clone.setAttribute("data-motion-clone", "");
  parent.insertBefore(clone, before);
  return clone;
}

/** Resolve when animations on the node and its ancestors have finished (e.g. before starting the camera). */
export async function motionSettled(node: Element | null | undefined) {
  const running: Animation[] = [];
  for (let element = node; element; element = element.parentElement)
    running.push(...element.getAnimations().filter((animation) => animation.playState === "running"));
  await Promise.all(running.map((animation) => animation.finished.catch(() => undefined)));
}
