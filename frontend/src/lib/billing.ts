/**
 * Paid plans (`billing_status`, `GET /me/billing`; docs/specs/subscriptions.md "Payments"): the
 * account's plan, its Stripe subscription and the tier catalog, as Settings → Billing shows them.
 * The server decides the plan from verified Stripe webhooks; this only words what it reports.
 * Checkout and the Customer Portal are Stripe's own pages (redirects); nothing about payment
 * methods passes through this app. The Apple app shows the same page read-only.
 */
import type { QuotaName, QuotaPlan } from "./post-quota";
import { t } from "./i18n";
import { formatNumber, locale } from "./i18n/format";

export type BillingInterval = "month" | "year";
export type PaidPlan = Exclude<QuotaPlan, "free">;
/** Every counted allowance of a plan: the publishing quotas and the profile photo checks. */
export type UsageName = QuotaName | "profile_checks";
export interface CatalogPlan {
  id: QuotaPlan;
  /** Gross prices (VAT included) in cents of the catalog currency. */
  price: { month: number; year: number };
  limits: Record<QuotaName, { month: number | null; day: number | null }> & { profile_checks?: { month: number | null; day: number | null } };
  /** Everything the plan may store at once (bytes), when the server's catalog names it. */
  storage_bytes?: number | null;
  /** How far ahead an event may start (days), when the catalog names it. */
  event_days?: number | null;
}
export interface BillingCatalog {
  /** Payments can start (Stripe keys configured). */
  available: boolean;
  currency: string;
  vat_included: boolean;
  plans: CatalogPlan[];
  /** Public photo units: a photo `photo`, a video `video` (missing from older servers: 1 and 5). */
  units?: { photo: number; video: number };
}
export interface BillingSubscription {
  /** Where it was bought: Stripe on the web or Apple in the apps. */
  source?: "stripe" | "apple";
  plan: PaidPlan;
  interval: BillingInterval;
  /** Stripe's status: active, trialing, past_due, canceled, unpaid, incomplete… */
  status: string;
  entitled: boolean;
  current_period_end: string;
  cancel_at_period_end: boolean;
  payment_failed: boolean;
}
export interface BillingStatus {
  available: boolean;
  /** The plan in force (a launch gift counts). */
  plan: QuotaPlan;
  /** The plan in force may publish (root posts, events, projects, communities): Plus and higher. */
  publishes: boolean;
  own_plan: QuotaPlan;
  promo_until: string | null;
  /** Show the launch promo's one-time welcome note (then `welcomeSeen()`). */
  welcome: boolean;
  /** The launch promo ends within 7 days. */
  promo_ending: boolean;
  /** Where the paying subscription was bought; the other side offers no purchase. */
  source: "stripe" | "apple" | null;
  apple?: { products: unknown[] };
  subscription: BillingSubscription | null;
  quota_month_ends_at: string;
  /** The Stripe portal can open (a customer exists). */
  manage: boolean;
  /** The launch gift ended: Plus at the normal price, never charged without Checkout. */
  offer: { plan: PaidPlan; reason: "launch_promo_ended"; promo_ended_at: string } | null;
  catalog: BillingCatalog;
  /** Without a paid plan one device goes on: this one is paused, or one has to be chosen. */
  device_choice?: "choose" | "paused" | null;
  /** Only on the return from Checkout: complete, open or expired. */
  checkout?: string;
}

/** Apple's page for changing or cancelling App Store subscriptions. */
/** Back from Stripe Checkout or the portal (`/?settings=plan&checkout=success&session_id=…`):
 * read once when the app loads, before start-up navigation (sign-in restore, sync, section
 * normalisation) can change the URL or close Settings. AppShell keeps Settings → Plan open
 * while it is pending; PlansSettings takes it, finishes the checkout and shows the result. */
export interface BillingReturn { checkout: string | null; session: string | null; changed: boolean }
let pendingReturn: BillingReturn | null = (() => {
  if (typeof window === "undefined") return null;
  const q = new URL(window.location.href).searchParams;
  const ret = { checkout: q.get("checkout"), session: q.get("session_id"), changed: Boolean(q.get("change") || q.get("portal")) };
  return q.get("settings") === "plan" && (ret.checkout || ret.changed) ? ret : null;
})();
export function billingReturnPending() { return pendingReturn !== null; }
export function takeBillingReturn(): BillingReturn | null {
  const ret = pendingReturn;
  pendingReturn = null;
  return ret;
}

export const APP_STORE_SUBSCRIPTIONS = "https://apps.apple.com/account/subscriptions";

export const PLAN_ORDER: QuotaPlan[] = ["free", "plus", "pro", "max"];

export function planName(plan: QuotaPlan) {
  switch (plan) {
    case "plus": return t("settings.planPlus");
    case "pro": return t("settings.planPro");
    case "max": return t("settings.planMax");
    default: return t("settings.planFree");
  }
}

/** "€2" or "€1.67": whole amounts without decimals. */
export function money(cents: number, currency: string) {
  const whole = cents % 100 === 0;
  return new Intl.NumberFormat(locale(), {
    style: "currency",
    currency: currency.toUpperCase(),
    minimumFractionDigits: whole ? 0 : 2,
    maximumFractionDigits: 2,
  }).format(cents / 100);
}

/** Months a yearly price gives free compared with twelve monthly payments (rounded). */
export function monthsFree(price: { month: number; year: number }) {
  return price.month ? Math.round((price.month * 12 - price.year) / price.month) : 0;
}

/** How the subscription stands, in one line. */
export function statusLine(s: BillingStatus, date: (iso: string) => string): string | null {
  const sub = s.subscription;
  if (sub?.entitled) {
    if (sub.status === "past_due") return t("settings.plansPaymentFailed");
    if (sub.cancel_at_period_end) return t("settings.plansEnds", { date: date(sub.current_period_end) });
    return t(sub.interval === "year" ? "settings.plansRenewsYearly" : "settings.plansRenewsMonthly", { date: date(sub.current_period_end) });
  }
  if (s.promo_until) return t("settings.plansGiftUntil", { date: date(s.promo_until) });
  return null;
}

/** A limit as the comparison shows it: "300 a month (20 a day)", or "No limit". */
export function limitText(limit: { month: number | null; day: number | null }, unit: "count" | "gib" = "count") {
  const n = (v: number) => (unit === "gib" ? formatNumber(v / 1024 ** 3) : formatNumber(v));
  if (limit.month == null && limit.day == null) return t("settings.plansNoLimit");
  if (limit.month == null) return t("settings.plansPerDay", { amount: n(limit.day ?? 0) });
  const month = unit === "gib" ? t("settings.plansGibPerMonth", { amount: n(limit.month) }) : t("settings.plansPerMonth", { amount: n(limit.month) });
  return limit.day == null ? month : t("settings.plansMonthAndDay", { month, day: n(limit.day) });
}

/**
 * The server's defaults (`limits.rs`) for what the catalog may not list per plan yet: storage
 * cap and event planning horizon. The catalog's own numbers win when present.
 */
const PLAN_EXTRAS: Record<QuotaPlan, { storage: number; eventDays: number | null }> = {
  free: { storage: 2 * 1024 ** 3, eventDays: null },
  plus: { storage: 10 * 1024 ** 3, eventDays: 92 },
  pro: { storage: 20 * 1024 ** 3, eventDays: 366 },
  max: { storage: 40 * 1024 ** 3, eventDays: 366 },
};
export function storageCap(plan: CatalogPlan) {
  return plan.storage_bytes ?? PLAN_EXTRAS[plan.id].storage;
}
/** The event planning horizon in whole months (92 days → 3, 366 → 12); null: no events. */
export function horizonMonths(plan: CatalogPlan) {
  const days = plan.event_days ?? PLAN_EXTRAS[plan.id].eventDays;
  return plan.id === "free" || !days ? null : Math.max(1, Math.round(days / 30.5));
}

/** Demo states the fixture backend can show (`?demo-plan=free|promo-ending`, kept for the tab). */
export type DemoPlan = "promo" | "free" | "promo-ending";
export function demoPlan(): DemoPlan {
  if (typeof window === "undefined") return "promo";
  const key = "socialhub.demo-plan";
  const asked = new URLSearchParams(window.location.search).get("demo-plan");
  try {
    if (asked) sessionStorage.setItem(key, asked);
    const kept = asked ?? sessionStorage.getItem(key);
    return kept === "free" || kept === "promo-ending" ? kept : "promo";
  } catch {
    return asked === "free" || asked === "promo-ending" ? asked : "promo";
  }
}

/**
 * The demo's billing page. Default: Plus on the launch promo, so the demo can publish. `free`:
 * a Free account (publishing opens the upgrade sheet); `promo-ending`: the promo's last week.
 * Payments are not open (no account to pay with).
 */
export function fixtureBilling(state: DemoPlan = "promo", now = new Date()): BillingStatus {
  const per = (month: number | null, day: number | null) => ({ month, day });
  const gib = 1024 ** 3;
  // New posts a day, public replies (month, day), public photo units (month, day), Met and close
  // replies a month, private items (month, day), GiB uploaded a month.
  const limits = (posts: number | null, p: number[], m: number[], priv: number, items: number[], up: number) => ({
    posts: per(null, posts), public_posts: per(p[0], p[1]), public_media: per(m[0], m[1]), private_posts: per(priv, null),
    private_media: per(items[0], items[1]), upload_bytes: per(up * gib, null), profile_checks: per(4, 2),
  });
  // docs/specs/subscriptions.md section 3 (owner decisions, 23 Dec 2026).
  const plans: CatalogPlan[] = [
    { id: "free", price: { month: 0, year: 0 }, limits: limits(null, [100, 10], [0, 0], 300, [0, 0], 1), storage_bytes: 2 * gib, event_days: null },
    { id: "plus", price: { month: 300, year: 3000 }, limits: limits(10, [400, 15], [45, 15], 1000, [600, 60], 3), storage_bytes: 10 * gib, event_days: 92 },
    { id: "pro", price: { month: 500, year: 5000 }, limits: limits(15, [750, 25], [75, 25], 3000, [2000, 150], 6), storage_bytes: 20 * gib, event_days: 366 },
    { id: "max", price: { month: 1000, year: 10000 }, limits: limits(20, [1000, 40], [160, 50], 6000, [5000, 300], 15), storage_bytes: 40 * gib, event_days: 366 },
  ];
  const monthEnd = new Date(now);
  monthEnd.setUTCMonth(monthEnd.getUTCMonth() + 1, 1);
  monthEnd.setUTCHours(0, 0, 0, 0);
  const promoDays = state === "promo-ending" ? 5 : 20;
  const promo = state === "free" ? null : new Date(now.getTime() + promoDays * 86_400_000).toISOString();
  return {
    available: false, plan: promo ? "plus" : "free", publishes: !!promo, own_plan: "free", promo_until: promo,
    welcome: false, promo_ending: state === "promo-ending", source: null, subscription: null,
    quota_month_ends_at: monthEnd.toISOString(), manage: false, offer: null,
    catalog: { available: false, currency: "eur", vat_included: true, plans, units: { photo: 1, video: 5 } },
  };
}
