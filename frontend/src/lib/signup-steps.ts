import { observable } from "./store";

/**
 * The signup steps in order, defined only here (owner, 30 Nov 2026). Web `AccountGate.tsx` and
 * the Apple app (`SignupSteps.swift` in SocialHubKit) follow this list.
 *
 * - `account`: email with its code, the public username (uniqueness check and suggestions) and
 *   the password; "Create account" turns the guest identity into an account and keeps its data,
 *   including the private name entered as a guest.
 * - `private`: the private name (prefilled from the guest phase, editable, required) and the
 *   required private photo (face and AI checks).
 * - `public`: the optional public photo (AI check).
 * - `background`: the optional private and public profile backgrounds (same checks, no face).
 * - `interests`: optional interests.
 * - `people`: optional local contact import.
 *
 * Later, once payments exist (after the first 100 free-month accounts), a `subscription` step
 * (€2 a month) slots in here, e.g. right after `account`. Add it to `SIGNUP_STEPS` and render it
 * in the signup dialog; the numbering ("Step 1 of 3") follows from this list.
 */
export const SIGNUP_STEPS = ["account", "private", "public", "background", "interests", "people"] as const;
export type SignupStepId = (typeof SIGNUP_STEPS)[number];
/** The steps shown after "Create account", in the dialog that follows it. */
export type ProfileStepId = Exclude<SignupStepId, "account">;
export const signupPhotos = observable({ step: null as ProfileStepId | null });

/** The step after `id`, or null when signup is finished. */
export function nextSignupStep(id: SignupStepId): ProfileStepId | null {
  const next = SIGNUP_STEPS[SIGNUP_STEPS.indexOf(id) + 1];
  return next && next !== "account" ? next : null;
}

/** "Step n of m" for the steps after the account step. */
export function signupProgress(id: ProfileStepId): { index: number; total: number } {
  const after = SIGNUP_STEPS.filter((step) => step !== "account");
  return { index: after.indexOf(id) + 1, total: after.length };
}
