/**
 * When this device looks again for devices that are missing from a chat (backend `group_maintain`).
 * Normally every ten minutes per chat. In a chat with new activity a device can be missing only
 * because it had no free key package at that moment (another chat had just taken it): the first
 * looks follow each other quickly, so that device can send within a minute instead of ten.
 */
export const USUAL_MS = 600_000;
export const EARLY_MS = 15_000;
export const EARLY_PASSES = 3;
const RECENT_MS = 180_000;

export interface Looked {
  /** When this device last looked (ms). */
  at: number;
  /** Early looks so far, since the page was opened. */
  early: number;
}

/** Whether to look now, and whether that is one of the few early looks. */
export function lookDue(now: number, last: Looked | undefined, activityAt: string | null | undefined): "usual" | "early" | null {
  if (!last || now - last.at >= USUAL_MS) return "usual";
  const recent = !!activityAt && now - Date.parse(activityAt) < RECENT_MS;
  return recent && last.early < EARLY_PASSES && now - last.at >= EARLY_MS ? "early" : null;
}
