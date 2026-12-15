import { fixtureBilling, type BillingStatus } from "#lib/billing";
import type { PostQuota } from "#lib/post-quota";
import type { PlansSettingsProps } from "./PlansSettings";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const now = new Date("2026-12-14T10:00:00Z");
const base = fixtureBilling("free", now);
const open: BillingStatus = { ...base, available: true, catalog: { ...base.catalog, available: true }, quota_month_ends_at: "2027-01-01T00:00:00Z" };
const subscription = { source: "stripe" as const, plan: "plus" as const, interval: "month" as const, status: "active", entitled: true, current_period_end: "2027-01-14T10:30:00Z", cancel_at_period_end: false, payment_failed: false };
const plus: BillingStatus = {
  ...open, plan: "plus", publishes: true, own_plan: "plus", manage: true, source: "stripe", quota_month_ends_at: "2027-01-14T10:30:00Z", subscription,
};
const left = (limit: number, used: number) => ({ limit, used, left: limit - used, resets_at: "2027-01-14T10:30:00Z" });
const quota: PostQuota = {
  plan: "plus", own_plan: "plus", promo_until: null, enforced: true, units: { photo: 1, video: 0 }, publishes: true, event_days: 92,
  storage: { limit: 10 * 1024 ** 3, used: 1.4 * 1024 ** 3, left: 8.6 * 1024 ** 3 },
  quotas: {
    public_posts: { month: left(300, 42), day: left(20, 3) }, public_media: { month: left(30, 12), day: left(10, 2) },
    private_posts: { month: left(1000, 120), day: null }, private_media: { month: left(600, 85), day: left(60, 4) },
    videos: { month: left(3, 1), day: left(1, 0) }, video_minutes: { month: left(9, 2), day: null },
    upload_bytes: { month: left(3 * 1024 ** 3, 700 * 1024 ** 2), day: null }, profile_checks: { month: left(4, 1), day: left(2, 1) },
  },
};
const callbacks = {
  onInterval: (interval: string) => action(`interval ${interval}`),
  onChoose: (plan: string) => action(`choose ${plan}`),
  onManage: () => action("manage"),
  onRetry: () => action("retry"),
};
const props: PlansSettingsProps = { status: open, interval: "month", busy: null, notice: null, quota: null, ...callbacks };
export default props;
export const variants: Record<string, PlansSettingsProps> = {
  yearly: { ...props, interval: "year" },
  subscribed: { ...props, status: plus, quota, notice: { kind: "ok", text: "Welcome to Plus! Your new limits apply now." } }, // i18n-ignore: preview fixture
  usage: { ...props, status: plus, quota },
  pastDue: { ...props, status: { ...plus, subscription: { ...subscription, status: "past_due", payment_failed: true } } },
  ending: { ...props, status: { ...plus, subscription: { ...subscription, cancel_at_period_end: true } } },
  apple: { ...props, status: { ...plus, manage: false, source: "apple", subscription: { ...subscription, source: "apple" } }, quota },
  promoEnding: { ...props, status: { ...fixtureBilling("promo-ending", now), available: true, catalog: open.catalog }, quota },
  promo: { ...props, status: fixtureBilling("promo", now) },
  offer: { ...props, status: { ...open, offer: { plan: "plus", reason: "launch_promo_ended", promo_ended_at: "2026-12-10T09:00:00Z" } } },
  unavailable: { ...props, status: base },
  loading: { ...props, status: null },
};
