import { easeInOut, easeOut, reducedMotion } from "#lib/motion";

/**
 * The Like animation shared by the post card and the full-screen viewer (owner, 3 Dec 2026:
 * the viewer's heart animates like the card's). Liking pops the heart (1 → 1.3 → 0.94 → 1,
 * 420 ms) while it fills red, bursts a ring and rolls the count; the viewer adds heart-shaped
 * waves that ripple outward. Unliking shrinks the heart a little and lets it settle back while
 * the red fades out, and rolls the count down. Reduced motion: only the colour changes.
 * Apple: `LikeHeart` in apple/SocialHub/Sources/Features/Posts/LikeHeart.swift.
 */
export interface LikeParts {
  heart?: Element | null;
  burst?: Element | null;
  count?: Element | null;
  /** Heart outlines that ripple outward, one after the other (viewer only). */
  waves?: readonly (Element | null)[];
}

export const LIKE_POP_MS = 420;
export const LIKE_WAVE_MS = 720;
export const LIKE_WAVE_STAGGER_MS = 140;

export function animateLike(parts: LikeParts, liked: boolean) {
  if (reducedMotion()) return;
  parts.count?.animate(
    { transform: [`translateY(${liked ? 7 : -7}px)`, "translateY(0)"], opacity: [0, 1] },
    { duration: 220, easing: easeInOut },
  );
  if (!liked) {
    parts.heart?.animate(
      [{ transform: "scale(1)" }, { transform: "scale(0.8)", offset: 0.45 }, { transform: "scale(1)" }],
      { duration: 300, easing: easeInOut },
    );
    return;
  }
  parts.heart?.animate(
    [{ transform: "scale(1)" }, { transform: "scale(1.3)", offset: 0.4 }, { transform: "scale(0.94)", offset: 0.72 }, { transform: "scale(1)" }],
    { duration: LIKE_POP_MS, easing: "cubic-bezier(0.34, 1.56, 0.64, 1)" },
  );
  parts.burst?.animate(
    { transform: ["scale(0.35)", "scale(1.7)"], opacity: [0.75, 0] },
    { duration: 460, easing: easeOut },
  );
  parts.waves?.forEach((wave, index) => wave?.animate(
    { transform: ["scale(0.8)", "scale(2.6)"], opacity: [0.7, 0] },
    { duration: LIKE_WAVE_MS, delay: 60 + index * LIKE_WAVE_STAGGER_MS, easing: easeOut, fill: "backwards" },
  ));
}

/** The card's 24×22 heart path, also used for the viewer's heart and its waves. */
export const HEART_PATH = "M12 20.3 10.6 19C5.4 14.4 2 11.3 2 7.5A5.4 5.4 0 0 1 7.5 2c1.7 0 3.4.8 4.5 2.1A6 6 0 0 1 16.5 2 5.4 5.4 0 0 1 22 7.5c0 3.8-3.4 6.9-8.6 11.5L12 20.3Z";
