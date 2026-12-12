/**
 * Add contact: the scanner ↔ contact form transition. One progress value, `--reveal` (0 = the
 * scanner, 1 = the form), drives everything in CSS (AddContactPage.css): the scanner and the
 * text above the sheet lift out and fade, the form rises and fades in, and the sheet's circle
 * travels up into the form's header circle. A drag sets the value directly (both ways); on
 * release, a tap or after a scan it eases to the nearer end from wherever it is, so there is
 * never a jump. Reduced motion: CSS keeps only the fades.
 */
import { fadeDuration, reducedMotion } from "./motion";

/** How far (fraction of the panel height) a drag travels for the whole transition. */
export const REVEAL_TRAVEL = 0.6;

export interface RevealAnimation {
  cancel(): void;
}

const easeOutCubic = (t: number) => 1 - (1 - t) ** 3;

/**
 * Ease from `from` to `to`, calling `set` every frame and `done` at the end. A fling (`velocity`
 * in px/ms) shortens the remaining time.
 */
export function animateReveal(from: number, to: number, set: (value: number) => void, done: () => void, velocity = 0): RevealAnimation {
  const distance = Math.abs(to - from);
  const base = reducedMotion() ? fadeDuration : 380;
  const duration = Math.max(90, base * distance / (1 + Math.min(2, velocity)));
  let frame = 0;
  let stopped = false;
  const start = performance.now();
  const step = (now: number) => {
    if (stopped) return;
    // The first frame can carry a timestamp from before this animation was scheduled.
    const t = Math.min(1, Math.max(0, (now - start) / duration));
    set(from + (to - from) * easeOutCubic(t));
    if (t < 1) frame = requestAnimationFrame(step);
    else done();
  };
  if (distance === 0) {
    queueMicrotask(done);
  } else {
    frame = requestAnimationFrame(step);
  }
  return {
    cancel() {
      stopped = true;
      cancelAnimationFrame(frame);
    },
  };
}
