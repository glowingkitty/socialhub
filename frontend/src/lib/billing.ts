/**
 * Paid plans (`billing_status`, `GET /me/billing`; docs/specs/subscriptions.md "Payments"): the
 * account's plan, its Stripe subscription and the tier catalog, as Settings → Plan shows them.
 * The server decides the plan from verified Stripe webhooks; this only words what it reports.
 * Checkout and the Customer Portal are Stripe's own pages (redirects); nothing about payment
 * methods passes through this app. The Apple app shows the same page read-only.
 */
import type { QuotaName, QuotaPlan } from "./post-quota";
import { t } from "./i18n";
import { formatNumber, locale } from "./i18n/format";

export type BillingInterval = "month" | "year";
export type PaidPlan = Exclude<QuotaPlan, "free">;
export interface CatalogPlan {
  id: QuotaPlan;
  /** Gross prices (VAT included) in cents of the catalog currency. */
  price: { month: number; year: number };
  limits: Record<QuotaName, { month: number | null; day: number | null }>;
}
export interface BillingCatalog {
  /** Payments can start (Stripe keys configured). */
  available: boolean;
  currency: string;
  vat_included: boolean;
  plans: CatalogPlan[];
}
export interface BillingSubscription {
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
  own_plan: QuotaPlan;
  promo_until: string | null;
  subscription: BillingSubscription | null;
  quota_month_ends_at: string;
  /** The Stripe portal can open (a customer exists). */
  manage: boolean;
  /** The launch gift ended: Plus at the normal price, never charged without Checkout. */
  offer: { plan: PaidPlan; reason: "launch_promo_ended"; promo_ended_at: string } | null;
  catalog: BillingCatalog;
  /** Only on the return from Checkout: complete, open or expired. */
  checkout?: string;
}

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

/** The demo's plan page: Free, payments not open (no account to pay with). */
export function fixtureBilling(): BillingStatus {
  const per = (month: number | null, day: number | null) => ({ month, day });
  const gib = 1024 ** 3;
  const limits = (p: number[], m: number[], priv: number, items: number[], v: number[], min: number, up: number) => ({
    public_posts: per(p[0], p[1]), public_media: per(m[0], m[1]), private_posts: per(priv, null),
    private_media: per(items[0], items[1]), videos: per(v[0], v[1]), video_minutes: per(min, null), upload_bytes: per(up * gib, null),
  });
  const plans: CatalogPlan[] = [
    { id: "free", price: { month: 0, year: 0 }, limits: limits([100, 10], [20, 5], 300, [150, 30], [2, 1], 10, 1) },
    { id: "plus", price: { month: 200, year: 2000 }, limits: limits([300, 20], [50, 10], 1000, [600, 60], [5, 2], 30, 5) },
    { id: "pro", price: { month: 500, year: 5000 }, limits: limits([1000, 50], [120, 25], 3000, [2000, 150], [15, 3], 120, 20) },
    { id: "max", price: { month: 1000, year: 10000 }, limits: limits([2000, 100], [250, 50], 6000, [5000, 300], [40, 5], 300, 50) },
  ];
  const monthEnd = new Date();
  monthEnd.setUTCMonth(monthEnd.getUTCMonth() + 1, 1);
  monthEnd.setUTCHours(0, 0, 0, 0);
  return {
    available: false, plan: "free", own_plan: "free", promo_until: null, subscription: null,
    quota_month_ends_at: monthEnd.toISOString(), manage: false, offer: null,
    catalog: { available: false, currency: "eur", vat_included: true, plans },
  };
}
