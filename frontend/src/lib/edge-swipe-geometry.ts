/**
 * The back swipe's numbers (lib/edge-swipe.ts), the same as the Apple app's `InteractivePop`
 * (SocialHubKit); no DOM, so unit specs run them in Node.
 */
/** Where the page behind starts (as a share of the width). */
export const PARALLAX = 0.3;
/** The dimming of the page behind at the start of the swipe. */
export const DIM = 0.12;
/** A touch that starts this close to the left edge (px) can start the swipe. */
export const EDGE = 24;

/** Back if released past half the width, or flicked to the right (px/s), never when flicked back. */
export function commits(translation: number, velocity: number, width: number) {
  if (width <= 0 || translation <= 0) return false;
  if (velocity > 500) return true;
  if (velocity < -300) return false;
  return translation > width * 0.5;
}
/** The page behind: from -30% of the width to 0 as the page in front leaves. */
export const behindOffset = (drag: number, width: number) => -(width - Math.min(Math.max(drag, 0), width)) * PARALLAX;
/** 0 at the start, 1 with the page fully out. */
export const progress = (drag: number, width: number) => (width > 0 ? Math.min(Math.max(drag / width, 0), 1) : 0);

/**
 * The finger's speed at release (px/s), over the last 100 ms only: a finger that stopped before
 * letting go is not a flick, however fast it moved earlier.
 */
export function releaseVelocity(samples: { x: number; t: number }[], releasedAt: number, window = 100) {
  const recent = samples.filter((sample) => releasedAt - sample.t <= window);
  if (recent.length < 2) return 0;
  const first = recent[0];
  const last = recent.at(-1)!;
  const elapsed = Math.max(last.t - first.t, 16) / 1000;
  return (last.x - first.x) / elapsed;
}
