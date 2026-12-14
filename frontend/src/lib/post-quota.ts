/**
 * Posting quotas of the account's plan (`post_quota`, `GET /me/quota`; docs/specs/subscriptions.md):
 * the composer's quota line, the cost of a draft and the friendly limit-reached messages.
 * The server counts and enforces; this only words what it reports. The fixture demo derives the
 * same shape from the posts saved in this browser (`fixtureQuota`).
 */
import type { Post } from "./types";
import { t } from "./i18n";
import { formatNumber } from "./i18n/format";
import { longDate } from "./moderation-copy";

export type QuotaName = "public_posts" | "public_media" | "private_posts" | "private_media" | "videos" | "video_minutes" | "upload_bytes";
export type QuotaPlan = "free" | "plus" | "pro" | "max";
export interface QuotaPeriod { limit: number; used: number; left: number; resets_at: string }
export interface QuotaMetric { month: QuotaPeriod | null; day: QuotaPeriod | null }
export interface PostQuota {
  plan: QuotaPlan;
  own_plan: QuotaPlan;
  /** End of the launch promo while it lasts. */
  promo_until: string | null;
  enforced: boolean;
  units: { photo: number; video: number };
  /** The publishing quotas, plus the public profile photo checks (`profile_checks`). */
  quotas: Record<QuotaName, QuotaMetric> & { profile_checks?: QuotaMetric };
  /** The plan may publish (Plus and higher); missing from older servers. */
  publishes?: boolean;
  /** Everything stored at once (bytes); `limit` null means no cap. */
  storage?: { limit: number | null; used: number; left: number | null };
  /** How far ahead an event may start under this plan, in days. */
  event_days?: number | null;
}
/** What a draft would use. */
export type QuotaCost = Partial<Record<QuotaName, number>>;
interface DraftMedia { kind: "image" | "video" | "audio"; duration?: number }

export const QUOTA_NAMES: QuotaName[] = ["public_posts", "public_media", "private_posts", "private_media", "videos", "video_minutes", "upload_bytes"];
const PAID_PLAN_NAMES = { plus: "Plus", pro: "Pro", max: "Max" } as const;

/** Minutes a post's videos count, rounded up per video (a video counts at least one). */
export function videoMinutes(media: DraftMedia[]) {
  return media.filter(({ kind }) => kind === "video").reduce((sum, { duration }) => sum + Math.max(1, Math.ceil((duration ?? 0) / 60)), 0);
}

/** What posting this draft counts, by the server's rules (a public video is `units.video` units). */
export function draftCost(audience: string, media: DraftMedia[], quota: PostQuota): QuotaCost {
  const videos = media.filter(({ kind }) => kind === "video").length;
  const minutes = videoMinutes(media);
  // Videos have their own allowance (`videos`); they no longer take photo units (units.video is 0).
  const own = videos ? { videos } : {};
  if (audience === "public")
    return { public_posts: 1, public_media: (media.length - videos) * quota.units.photo + videos * quota.units.video, video_minutes: minutes, ...own };
  return { private_posts: 1, private_media: media.length, video_minutes: minutes, ...own };
}

/** The period with less left (ties: the day, which resets sooner). */
export function tightest(metric: QuotaMetric | undefined): (QuotaPeriod & { period: "month" | "day" }) | null {
  const day = metric?.day ? { ...metric.day, period: "day" as const } : null;
  const month = metric?.month ? { ...metric.month, period: "month" as const } : null;
  if (!day || !month) return day ?? month;
  return day.left <= month.left ? day : month;
}

/** The first quota this draft would go over, if the server enforces them. */
export function exceeded(quota: PostQuota | null | undefined, cost: QuotaCost): QuotaName | null {
  if (!quota?.enforced) return null;
  for (const name of QUOTA_NAMES) {
    const amount = cost[name] ?? 0;
    if (!amount) continue;
    const metric = quota.quotas[name];
    // A period that has ended meanwhile is no reason to stop (the server has the fresh count).
    if ([metric?.month, metric?.day].some((period) => period && amount > period.left && Date.parse(period.resets_at) > Date.now())) return name;
  }
  return null;
}

const span = (period: "month" | "day") => period === "day" ? t("composer.quotaToday") : t("composer.quotaMonth");

export function resetWords(period: QuotaPeriod & { period: "month" | "day" }) {
  return period.period === "day" ? t("composer.quotaTomorrow") : t("composer.quotaOnDate", {
    date: longDate(period.resets_at, { withYear: false, timeZone: "UTC" }),
  });
}

export function formatBytes(bytes: number) {
  const gib = bytes / 1024 ** 3;
  if (gib >= 1) return formatNumber(gib, { style: "unit", unit: "gigabyte", maximumFractionDigits: 1 });
  return formatNumber(Math.max(1, Math.round(bytes / 1024 ** 2)), { style: "unit", unit: "megabyte" });
}

export function promoNote(quota: PostQuota | null | undefined) {
  if (!quota?.promo_until) return "";
  const plan = quota.plan === "free" ? t("composer.quotaFreePlan") : PAID_PLAN_NAMES[quota.plan];
  return t("composer.quotaPromo", { plan, date: longDate(quota.promo_until) });
}

/** Posts left for this audience at which the composer starts to say so (owner request, 29 Nov 2026). */
export const QUOTA_NOTE_AT = 2;
/**
 * The composer's quota note: nothing while there is room (the server enforces the limits in the
 * background); a gentle note when `QUOTA_NOTE_AT` or fewer posts are left for this audience,
 * e.g. "2 public posts left today. More tomorrow." Used up is `limitMessage`.
 */
export function quotaNote(quota: PostQuota | null | undefined, audience: string) {
  if (!quota?.enforced) return "";
  const available = tightest(quota.quotas[audience === "public" ? "public_posts" : "private_posts"]);
  if (!available || available.left <= 0 || available.left > QUOTA_NOTE_AT || Date.parse(available.resets_at) <= Date.now()) return "";
  const key = audience === "public" ? "composer.quotaPublicLeft" : "composer.quotaPrivateLeft";
  return t(key, { count: available.left, period: span(available.period), reset: resetWords(available) });
}

/** @deprecated The always-visible quota line is gone; kept for the Apple reference parity check. */
export function quotaLine(quota: PostQuota | null | undefined, audience: string) {
  return quotaNote(quota, audience);
}

/** A friendly sentence for a used-up quota (from the composer's check or a server `quota_*` error). */
export function limitMessage(name: QuotaName, quota: PostQuota | null | undefined, hasVideo = false) {
  const available = quota && tightest(quota.quotas[name]);
  if (!quota || !available) return t("composer.quotaLimit");
  const { left, limit } = available;
  const period = span(available.period);
  const reset = resetWords(available);
  switch (name) {
    case "public_posts":
      return t("composer.quotaLimitPublicPosts", { limit, period, reset });
    case "public_media": {
      const video = hasVideo ? t("composer.quotaVideoUnits", { units: quota.units.video }) : "";
      return t("composer.quotaLimitPublicMedia", { left, limit, period, video, reset });
    }
    case "private_posts":
      return t("composer.quotaLimitPrivatePosts", { limit, period, reset });
    case "private_media":
      return t("composer.quotaLimitPrivateMedia", { left, limit, period, reset });
    case "videos":
      return t("composer.quotaLimitVideos", { limit, period, reset });
    case "video_minutes":
      return t("composer.quotaLimitVideoMinutes", { left, limit, period, reset });
    case "upload_bytes":
      return t("composer.quotaLimitUploads", { size: formatBytes(limit), period, reset });
  }
}

/** The quota a server `quota_*` error names, if any. */
export function quotaError(error: unknown): QuotaName | null {
  const match = /quota_(public_posts|public_media|private_posts|private_media|videos|video_minutes|upload_bytes)/.exec(String((error as Error)?.message ?? error));
  return (match?.[1] as QuotaName | undefined) ?? null;
}

/** The Free plan's numbers (the server's defaults, `limits.rs`), for the fixture demo. */
const FREE: Record<QuotaName, [number | null, number | null]> = {
  public_posts: [100, 10], public_media: [20, 5], private_posts: [300, null],
  private_media: [150, 30], videos: [2, 1], video_minutes: [10, null], upload_bytes: [1024 ** 3, null],
};

/** The demo plan's limits (from the fixture catalog) and promo state; default: the Free table. */
export type FixturePlan = {
  id: QuotaPlan; promo_until: string | null; publishes: boolean;
  limits: Record<string, { month: number | null; day: number | null }>;
};

/** The fixture demo's quota on the demo plan, counting the posts saved in this browser. */
export function fixtureQuota(posts: Post[], meId: string, now = new Date(), plan?: FixturePlan): PostQuota {
  const monthStart = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), 1);
  const dayStart = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate());
  const monthEnd = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth() + 1, 1)).toISOString();
  const dayEnd = new Date(dayStart + 86_400_000).toISOString();
  const mine = posts.filter((post) => post.localDemo && post.authorId === meId && post.createdAt);
  const count = (pub: boolean, since: number) => mine.filter((post) => (post.audience === "public") === pub && Date.parse(post.createdAt!) >= since).length;
  const used: Partial<Record<QuotaName, [number, number]>> = {
    public_posts: [count(true, monthStart), count(true, dayStart)],
    private_posts: [count(false, monthStart), count(false, dayStart)],
    videos: [mine.filter((post) => post.video && Date.parse(post.createdAt!) >= monthStart).length, mine.filter((post) => post.video && Date.parse(post.createdAt!) >= dayStart).length],
  };
  const period = (limit: number | null, n: number, resets_at: string): QuotaPeriod | null =>
    limit === null ? null : { limit, used: n, left: Math.max(0, limit - n), resets_at };
  const quotas = Object.fromEntries(QUOTA_NAMES.map((name) => {
    const own = plan?.limits[name];
    const [month, day] = own ? [own.month, own.day] : FREE[name];
    const [m, d] = used[name] ?? [0, 0];
    return [name, { month: period(month, m, monthEnd), day: period(day, d, dayEnd) }];
  })) as Record<QuotaName, QuotaMetric>;
  return {
    plan: plan?.id ?? "free", own_plan: "free", promo_until: plan?.promo_until ?? null, enforced: true,
    units: { photo: 1, video: 0 }, quotas, ...(plan ? { publishes: plan.publishes } : {}),
  };
}
