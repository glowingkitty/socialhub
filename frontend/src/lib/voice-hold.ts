/**
 * Press and hold the microphone to record a voice message, the way WhatsApp, Telegram and Signal
 * do it (docs/specs/chat-files.md "Recording"): release sends; slide left to cancel; slide up to
 * lock and record hands-free; a quick tap only shows "Hold to record". Mouse, touch and pen
 * work the same. Apple: `VoiceHold` in SocialHubKit (same thresholds).
 */
/** Slide this far left (px) to cancel. */
export const HOLD_CANCEL_PX = 110;
/** Slide this far up (px) to lock. */
export const HOLD_LOCK_PX = 80;
/** Shorter presses are a tap: nothing is sent, "Hold to record" shows. */
export const HOLD_MIN_MS = 400;

export type HoldOutcome = "cancel" | "lock" | null;

/** Where a slide has got to: dx/dy only count left and up (never positive). */
export function holdOffset(startX: number, startY: number, x: number, y: number) {
  return { dx: Math.min(0, x - startX), dy: Math.min(0, y - startY) };
}

/** What a slide does once it passes a threshold; up wins over left (lock is the safer one). */
export function holdOutcome(dx: number, dy: number): HoldOutcome {
  if (-dy >= HOLD_LOCK_PX) return "lock";
  if (-dx >= HOLD_CANCEL_PX) return "cancel";
  return null;
}

/** A release after this long sends; shorter is a tap. */
export const isTap = (heldMs: number) => heldMs < HOLD_MIN_MS;
