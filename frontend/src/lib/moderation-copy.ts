/**
 * Plain-language moderation wording shared by the hidden-post notice, Settings → Moderation status
 * and the in-app banner (docs/specs/posting.md "Strikes"; owner decisions, 30 Nov 2026). Strikes
 * are private: nothing here is shown in the composer, on posts or on the profile.
 */
import type { ModerationStanding } from "./backend/types";

/** What the account's active strikes lead to next (the server's `next_step`, else the same rule). */
export function nextStepText(standing: ModerationStanding | null | undefined) {
  if (!standing) return "";
  if (standing.next_step !== undefined) return standing.next_step;
  const n = standing.active_strikes;
  if (n <= 0) return "";
  if (n === 1)
    return "This is your first strike, a warning. It counts for 30 days. A second strike within that time means 7 days without public posting. A third strike suspends your account until a person has reviewed it; it is not deleted.";
  if (n === 2)
    return "This is your second strike: 7 days without public posting. A third strike within 30 days suspends your account until a person has reviewed it; it is not deleted.";
  return "Your account is suspended until a person has reviewed it. It is not deleted; only a person can decide about your account.";
}

/** The rules in a few lines, for Settings → Moderation status. */
export const MODERATION_RULES = [
  "One strike is a warning. Each strike counts for 30 days.",
  "A second strike within 30 days means 7 days without public posting.",
  "A third strike suspends your account until a person has reviewed it. Your account is never deleted automatically.",
  "A post the check stops before publishing gives no strike on its own. Three stopped posts within 7 days count as one strike; a credible threat of violence counts at once.",
];

/** Where a strike came from, in plain words. */
export function strikeSource(source: string | undefined, attempts?: number) {
  if (source === "report") return "A post or comment of yours was reported and breaks the guidelines.";
  if (source === "tag") return "Interest tags the check stopped before they were shown.";
  if (source === "attempt") return attempts && attempts > 1 ? `${attempts} posts stopped before publishing within 7 days.` : "A post stopped before publishing (a threat of violence).";
  return "";
}
