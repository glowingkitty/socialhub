/**
 * Signing up for Plus (Guest and Plus): account, payment on Stripe's page, "You have Plus". This only
 * remembers, in this tab, that the sign-up is under way, so the way back from Stripe ends on the right page.
 */
import { observable } from "./store";
import { GUEST_PLUS } from "./guest-plus";
import type { BillingReturn, BillingStatus } from "./billing";

const KEY = "socialhub.plus-signup";
export const plusSignup = observable({ pending: GUEST_PLUS && read() });

function read(): boolean {
  try { return sessionStorage.getItem(KEY) === "1"; } catch { return false; }
}
export function startPlusSignup() {
  if (!GUEST_PLUS) return;
  plusSignup.pending = true;
  try { sessionStorage.setItem(KEY, "1"); } catch { /* storage off: the plan page finishes the purchase */ }
}
export function endPlusSignup() {
  plusSignup.pending = false;
  try { sessionStorage.removeItem(KEY); } catch { /* nothing kept */ }
}

export type PlusStep = "done" | "pay" | "stopped" | "unconfirmed";
/** What comes next. Whoever has Plus already (the free first month) is never sent to pay. */
export function plusStep(status: Pick<BillingStatus, "plan">, back: Pick<BillingReturn, "checkout"> | null): PlusStep {
  if (status.plan !== "free") return "done";
  if (!back?.checkout) return "pay";
  return back.checkout === "success" ? "unconfirmed" : "stopped";
}
