/**
 * Posting quotas of the account's plan (`post_quota`, `GET /me/quota`; docs/specs/subscriptions.md):
 * the composer's quota line, the cost of a draft and the friendly limit-reached messages.
 * The server counts and enforces; this only words what it reports. The fixture demo derives the
 * same shape from the posts saved in this browser (`fixtureQuota`).
 */
import type { Post } from "./types";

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
  quotas: Record<QuotaName, QuotaMetric>;
}
/** What a draft would use. */
export type QuotaCost = Partial<Record<QuotaName, number>>;
interface DraftMedia { kind: "image" | "video"; duration?: number }

export const QUOTA_NAMES: QuotaName[] = ["public_posts", "public_media", "private_posts", "private_media", "videos", "video_minutes", "upload_bytes"];
const PLAN_NAMES: Record<QuotaPlan, string> = { free: "Free", plus: "Plus", pro: "Pro", max: "Max" };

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

const longDate = (iso: string) => new Date(iso).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric" });
const dayMonth = (iso: string) => new Date(iso).toLocaleDateString("en-GB", { day: "numeric", month: "long", timeZone: "UTC" });
const span = (period: "month" | "day") => period === "day" ? "today" : "this month";
/** When a period starts again, in words: "tomorrow" or "on 1 December". */
export function resetWords(period: QuotaPeriod & { period: "month" | "day" }) {
  return period.period === "day" ? "tomorrow" : `on ${dayMonth(period.resets_at)}`;
}
export function formatBytes(bytes: number) {
  const gib = bytes / 1024 ** 3;
  if (gib >= 1) return `${Number.isInteger(gib) ? gib : gib.toFixed(1)} GB`;
  return `${Math.max(1, Math.round(bytes / 1024 ** 2))} MB`;
}

/** "Plus until 28 December 2026" while the launch promo lasts. */
export function promoNote(quota: PostQuota | null | undefined) {
  return quota?.promo_until ? `${PLAN_NAMES[quota.plan]} until ${longDate(quota.promo_until)}, a launch gift.` : "";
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
  const t = tightest(quota.quotas[audience === "public" ? "public_posts" : "private_posts"]);
  if (!t || t.left <= 0 || t.left > QUOTA_NOTE_AT || Date.parse(t.resets_at) <= Date.now()) return "";
  const noun = audience === "public" ? "public post" : "post to Met and Close friends";
  const plural = audience === "public" ? "public posts" : "posts to Met and Close friends";
  return `${t.left} ${t.left === 1 ? noun : plural} left ${span(t.period)}. More ${resetWords(t)}.`;
}

/** @deprecated The always-visible quota line is gone; kept for the Apple reference parity check. */
export function quotaLine(quota: PostQuota | null | undefined, audience: string) {
  return quotaNote(quota, audience);
}

/** A friendly sentence for a used-up quota (from the composer's check or a server `quota_*` error). */
export function limitMessage(name: QuotaName, quota: PostQuota | null | undefined, hasVideo = false) {
  const t = quota ? tightest(quota.quotas[name]) : null;
  const draft = "Your draft is still here.";
  if (!t) return `You’ve reached a limit of your plan for now. ${draft}`;
  const when = resetWords(t);
  switch (name) {
    case "public_posts":
      return `You’ve shared all ${t.limit} public posts for ${span(t.period)}. You can post publicly again ${when}, or share this with Met or Close friends now. ${draft}`;
    case "public_media":
      return `This post has more public photos than you have left ${span(t.period)}: ${t.left} of ${t.limit}${hasVideo ? ` (a video counts as ${quota!.units.video})` : ""}. Remove some, share it with Met or Close friends, or post it publicly ${when}. ${draft}`;
    case "private_posts":
      return `You’ve shared all ${t.limit} posts to Met and Close friends for ${span(t.period)}. You can post again ${when}. ${draft}`;
    case "private_media":
      return `This post has more photos and videos than you have left ${span(t.period)}: ${t.left} of ${t.limit}. Remove some, or post them ${when}. ${draft}`;
    case "videos":
      return `You’ve shared all ${t.limit} videos for ${span(t.period)}. You can add a video again ${when}, or post photos now. ${draft}`;
    case "video_minutes":
      return `This video is longer than the ${t.left} of ${t.limit} video minutes you have left ${span(t.period)}. Choose a shorter video, or post it ${when}. ${draft}`;
    case "upload_bytes":
      return `You’ve uploaded ${formatBytes(t.limit)} ${span(t.period)}, the limit of your plan. Uploads open again ${when}. ${draft}`;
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

/** The fixture demo's quota: the Free plan, counting the posts saved in this browser. */
export function fixtureQuota(posts: Post[], meId: string, now = new Date()): PostQuota {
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
    const [month, day] = FREE[name];
    const [m, d] = used[name] ?? [0, 0];
    return [name, { month: period(month, m, monthEnd), day: period(day, d, dayEnd) }];
  })) as Record<QuotaName, QuotaMetric>;
  return { plan: "free", own_plan: "free", promo_until: null, enforced: true, units: { photo: 1, video: 0 }, quotas };
}
