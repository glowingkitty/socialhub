/**
 * Signing up for Plus (Guest and Plus): account, payment on Stripe's page, "You have Plus". This only
 * remembers, in this tab, that the sign-up is under way, so the way back from Stripe ends on the right page.
 */
import { observable } from "./store";
import { GUEST_PLUS } from "./guest-plus";
import type { BillingReturn, BillingStatus } from "./billing";

const KEY = "socialhub.plus-signup";
/** `left`: this tab went to Stripe's page. Coming back without an answer (the browser's Back) must not send people there again. */
export const plusSignup = observable({ pending: GUEST_PLUS && read() !== null, left: GUEST_PLUS && read() === "paying" });

function read(): string | null {
  try { return sessionStorage.getItem(KEY); } catch { return null; }
}
export function startPlusSignup() { mark("1"); }
/** Right before leaving for Stripe's page. */
export function leaveForPayment() { mark("paying"); }
function mark(value: "1" | "paying") {
  if (!GUEST_PLUS) return;
  plusSignup.pending = true;
  plusSignup.left = value === "paying";
  try { sessionStorage.setItem(KEY, value); } catch { /* storage off: the plan page finishes the purchase */ }
}
export function endPlusSignup() {
  plusSignup.pending = false;
  plusSignup.left = false;
  try { sessionStorage.removeItem(KEY); } catch { /* nothing kept */ }
}

export type PlusStep = "done" | "pay" | "stopped" | "unconfirmed";
/** What comes next. Whoever has Plus already (the free first month) is never sent to pay. */
export function plusStep(status: Pick<BillingStatus, "plan">, back: Pick<BillingReturn, "checkout"> | null, left = false): PlusStep {
  if (status.plan !== "free") return "done";
  if (!back?.checkout) return left ? "stopped" : "pay";
  return back.checkout === "success" ? "unconfirmed" : "stopped";
}
