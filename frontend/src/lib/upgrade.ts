/**
 * The account's billing status for the whole app, and the upgrade sheet's request
 * (docs/specs/subscriptions.md "Owner decisions, 14 Dec 2026"): a Free account chats, reads and
 * joins; publishing (root posts, events, projects, communities) and message requests (owner,
 * 1 Jan 2027) need Plus. The server enforces
 * it (402 `plan_required`, `plan_horizon`); this only opens the upgrade sheet in context, where
 * someone tries to publish, instead of the creation flow. No banners.
 */
import { observable, useStore } from "./store";
import { backend } from "./backend";
import { errorCode, horizonDays } from "./backend/errors";
import type { BillingStatus } from "./billing";

export type UpgradeReason = "post" | "event" | "project" | "community" | "message";
export type UpgradeRequest =
  | { kind: "plan"; reason?: UpgradeReason }
  /** An event starts later than the plan's horizon allows; `days` once known. */
  | { kind: "horizon"; days: number | null };

export const billingState = observable({
  status: null as BillingStatus | null,
  request: null as UpgradeRequest | null,
});

let loading: Promise<BillingStatus | null> | null = null;
/** Loads (or reloads) the account's billing status; null without an account that has a plan. */
export function refreshBilling(): Promise<BillingStatus | null> {
  const api = backend().billing;
  if (!api) {
    billingState.status = null;
    return Promise.resolve(null);
  }
  loading ??= api.status()
    .then((status) => (billingState.status = status ?? null))
    .catch(() => billingState.status)
    .finally(() => { loading = null; });
  return loading;
}

/**
 * The account may publish. Unknown (still loading, no account, an older server) counts as yes:
 * the server decides, and a refusal opens the sheet through `upgradeFromError`.
 */
export function publishes() {
  return billingState.status?.publishes !== false;
}

export function useBilling() {
  useStore();
  return billingState.status;
}

export function requestUpgrade(reason?: UpgradeReason) {
  billingState.request = { kind: "plan", reason };
}
export function closeUpgrade() {
  billingState.request = null;
}

/** Opens the upgrade sheet instead of `reason`'s creation flow when the account can't publish. */
export function needsUpgrade(reason: UpgradeReason) {
  if (publishes()) return false;
  requestUpgrade(reason);
  return true;
}

/**
 * A create call failed with 402 `plan_required` or `plan_horizon`: open the upgrade sheet (the
 * draft stays where it is) and report true; anything else stays the caller's error.
 */
export function upgradeFromError(error: unknown, reason: UpgradeReason) {
  const code = errorCode(error);
  if (code.includes("plan_horizon")) {
    const days = horizonDays(error);
    billingState.request = { kind: "horizon", days };
    if (days === null) {
      void backend().posts.quota?.().then((quota) => {
        const request = billingState.request;
        if (request?.kind === "horizon" && quota?.event_days) billingState.request = { kind: "horizon", days: quota.event_days };
      }).catch(() => {});
    }
    return true;
  }
  if (!code.includes("plan_required")) return false;
  requestUpgrade(reason);
  // The plan changed meanwhile (the promo ended): the next tap asks first.
  void refreshBilling();
  return true;
}
