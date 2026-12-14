import { fixtureBilling, type BillingStatus } from "#lib/billing";
import type { PostQuota } from "#lib/post-quota";
import type { PlansSettingsProps } from "./PlansSettings";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const base = fixtureBilling();
const open: BillingStatus = { ...base, available: true, catalog: { ...base.catalog, available: true }, quota_month_ends_at: "2027-01-01T00:00:00Z" };
const plus: BillingStatus = {
  ...open, plan: "plus", own_plan: "plus", manage: true, quota_month_ends_at: "2027-01-14T10:30:00Z",
  subscription: { plan: "plus", interval: "month", status: "active", entitled: true, current_period_end: "2027-01-14T10:30:00Z", cancel_at_period_end: false, payment_failed: false },
};
const left = (limit: number, used: number) => ({ limit, used, left: limit - used, resets_at: "2027-01-14T10:30:00Z" });
const quota: PostQuota = {
  plan: "plus", own_plan: "plus", promo_until: null, enforced: true, units: { photo: 1, video: 0 },
  quotas: {
    public_posts: { month: left(300, 42), day: left(20, 3) }, public_media: { month: left(50, 12), day: left(10, 2) },
    private_posts: { month: left(1000, 120), day: null }, private_media: { month: left(600, 85), day: left(60, 4) },
    videos: { month: left(5, 1), day: left(2, 0) }, video_minutes: { month: left(30, 2), day: null },
    upload_bytes: { month: left(5 * 1024 ** 3, 700 * 1024 ** 2), day: null },
  },
};
const callbacks = {
  onInterval: (interval: string) => action(`interval ${interval}`),
  onChoose: (plan: string) => action(`choose ${plan}`),
  onManage: () => action("manage"),
  onToggleLeft: () => action("toggle left"),
};
const props: PlansSettingsProps = { status: open, interval: "month", busy: null, notice: null, quota: null, showLeft: false, ...callbacks };
export default props;
export const variants: Record<string, PlansSettingsProps> = {
  yearly: { ...props, interval: "year" },
  subscribed: { ...props, status: plus, quota, showLeft: true, notice: { kind: "ok", text: "Welcome to Plus! Your new limits apply now." } }, // i18n-ignore: preview fixture
  pastDue: { ...props, status: { ...plus, subscription: { ...plus.subscription!, status: "past_due", payment_failed: true } } },
  ending: { ...props, status: { ...plus, subscription: { ...plus.subscription!, cancel_at_period_end: true } } },
  offer: { ...props, status: { ...open, offer: { plan: "plus", reason: "launch_promo_ended", promo_ended_at: "2026-12-10T09:00:00Z" } } },
  unavailable: { ...props, status: base },
  loading: { ...props, status: null },
};
