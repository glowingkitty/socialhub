/**
 * The public demo's stand-in for the server's moderation (docs/specs/posting.md "Strikes",
 * "Reports", "Editing", "Comments", "Paid partnership"): a few fixed phrases instead of the
 * model, answers and strikes kept in this browser. The real build asks the server through the
 * shared core; nothing here is used there.
 */
import { privatePrefs } from "./secure-store";
import type { ModerationNotice, ModerationStanding, ModerationStrike, ReportAnswer, ReportCategory } from "./backend/types";
import type { ModerationStatement } from "./types";
import { PRIORITY_REASONS } from "./report-reasons";
import { t } from "./i18n";

/** Demo phrases per guideline category (lower case; a post or comment containing one breaks it). */
const RULES: [string, string[]][] = [
  ["harassment", ["idiot", "moron", "loser"]],
  ["hate", ["subhuman"]],
  ["threat", ["i know where you live", "i will hurt you", "watch your back"]],
  ["violence", ["watch him bleed"]],
  ["sexual", ["nude pics", "explicit sex"]],
  ["spam", ["buy now", "limited offer", "free followers", "click this link", "dm me for crypto"]],
];
/** Comments have stricter spam rules: no self-promotion. */
const SELF_PROMOTION = ["follow me", "check out my", "my shop", "use my code"];
/** Looks like paid promotion: a nudge to label the post, never a block. */
const PROMOTION = ["sponsored by", "use my code", "#ad ", "paid partnership with"];

/** The same generic reasons the server gives (moderation.rs `reason`). */
export const GUIDELINE_REASONS: Record<string, string> = {
  harassment: "It looks like harassment or bullying of a person.",
  hate: "It looks like hate or discrimination against people for who they are.",
  violence: "It shows or glorifies graphic violence.",
  threat: "It looks like a threat of violence.",
  sexual: "Public posts can't contain sexual content.",
  spam: "It looks like ad spam, or self-promotion in a comment.",
  toxic: "It is insulting or abusive.",
};

export function demoCheck(text: string, context: "post" | "comment" = "post"): { breaks: boolean; category: string; reason: string } {
  const lower = `${text.toLowerCase()} `;
  for (const [category, phrases] of RULES) {
    if (phrases.some((phrase) => lower.includes(phrase))) return { breaks: true, category, reason: GUIDELINE_REASONS[category] ?? "" };
  }
  if (context === "comment" && SELF_PROMOTION.some((phrase) => lower.includes(phrase)))
    return { breaks: true, category: "spam", reason: GUIDELINE_REASONS.spam };
  return { breaks: false, category: "none", reason: "" };
}

export const looksLikePaidPromotion = (text: string) => PROMOTION.some((phrase) => `${text.toLowerCase()} `.includes(phrase));

/** A statement of reasons in the server's shape (strikes.rs `statement`). */
export function statement(decision: string, category: string, reason: string, postId?: string, automated = true): ModerationStatement {
  return {
    decision, category, reason,
    guideline: `/legal/guidelines#${category && category !== "none" ? category : "rules"}`,
    automated,
    automated_note: automated
      ? "This decision was made automatically by our moderation system. A person reviews it if you appeal."
      : "A person made this decision.",
    appeal: postId
      ? { route: `/posts/${postId}/appeal`, how: "Tap Appeal and tell us why you think this is a mistake. A person will review it." }
      : { how: "Appeal the strikes that led to this, or reply to the email from the moderation team. A person will review it." },
  };
}

const KEY = "socialhub-demo-moderation-v1";
const DAY = 24 * 3600 * 1000;
interface DemoModeration {
  /** Report answers per post version (`id:revision`), as the server stores them. */
  answers: Record<string, Omit<ReportAnswer, "stored" | "hidden"> & { priority?: boolean }>;
  strikes: ModerationStrike[];
  /** Report ids sent for human review. */
  reviews: string[];
  /** Rejected attempts (time, category, whether a strike already counted it). */
  attempts: { at: string; category: string; counted: boolean }[];
  /** Hidden posts of yours (a confirmed report). */
  notices: ModerationNotice[];
}
function load(): DemoModeration {
  try {
    const data = JSON.parse(privatePrefs.get(KEY) ?? "null") as Partial<DemoModeration> | null;
    return { answers: data?.answers ?? {}, strikes: data?.strikes ?? [], reviews: data?.reviews ?? [], attempts: data?.attempts ?? [], notices: data?.notices ?? [] };
  } catch {
    return { answers: {}, strikes: [], reviews: [], attempts: [], notices: [] };
  }
}
function save(data: DemoModeration) {
  try { privatePrefs.set(KEY, JSON.stringify(data)); } catch { /* this visit only */ }
}

function savedReport(data: DemoModeration, key: string): ReportAnswer | null {
  const known = data.answers[key];
  if (!known) return null;
  const { priority, ...answer } = known;
  return { ...answer, id: answer.id ?? `demo-report-${key}`,
    result: priority && answer.result !== "removed" ? "review" : answer.result, stored: true };
}

export function demoReportReceipt(target: { id: string; revision?: number }): ReportAnswer | null {
  return savedReport(load(), `${target.id}:${target.revision ?? 0}`);
}

/** Report a post or comment: the stored answer for this version, or a fresh demo check. */
export function demoReport(target: { id: string; text: string; revision?: number }, category: ReportCategory): ReportAnswer {
  const data = load();
  const key = `${target.id}:${target.revision ?? 0}`;
  const known = savedReport(data, key);
  if (known) return known;
  const priority = category === "threat" || category === "hate" || PRIORITY_REASONS.some(([value]) => value === category);
  const check = demoCheck(target.text);
  const result: ReportAnswer["result"] = check.breaks ? "removed" : category === "other" ? "review" : "allowed";
  const answer = { id: `demo-report-${crypto.randomUUID()}`, result,
    category: check.breaks ? check.category : category, reason: check.reason, reported_at: new Date().toISOString() };
  data.answers[key] = { ...answer, priority };
  save(data);
  return { ...answer, result: priority && result !== "removed" ? "review" : result, stored: false };
}
export function demoHumanReview(reportId: string) {
  const data = load();
  if (!data.reviews.includes(reportId)) data.reviews.push(reportId);
  save(data);
}

function addStrike(data: DemoModeration, postId: string, category: string, reason: string, source: string, attempts?: number) {
  const now = Date.now();
  data.strikes.push({
    id: `demo-strike-${crypto.randomUUID()}`, post_id: postId, category, reason,
    created_at: new Date(now).toISOString(), expires_at: new Date(now + 30 * DAY).toISOString(),
    appeal: null, statement: statement("strike", category, reason, postId), source,
    ...(attempts ? { attempts_counted: attempts } : {}),
  });
}

/**
 * One of your posts, comments or edits the demo check stopped before anyone saw it (an attempt,
 * like strikes.rs): one attempt gives no strike; three within 7 days give one; a credible threat
 * of violence gives one at once. Returns whether a strike was added.
 */
export function demoAttempt(postId: string, category: string, reason: string): boolean {
  const data = load();
  const now = Date.now();
  data.attempts.push({ at: new Date(now).toISOString(), category, counted: category === "threat" });
  let strike = false;
  if (category === "threat") {
    addStrike(data, postId, category, reason, "attempt", 1);
    strike = true;
  } else {
    const open = data.attempts.filter((attempt) => !attempt.counted && attempt.category !== "threat" && now - new Date(attempt.at).getTime() <= 7 * DAY);
    if (open.length >= 3) {
      for (const attempt of open) attempt.counted = true;
      addStrike(data, postId, category, reason, "attempt", open.length);
      strike = true;
    }
  }
  data.attempts = data.attempts.filter((attempt) => now - new Date(attempt.at).getTime() <= 30 * DAY);
  save(data);
  return strike;
}

/** A report confirmed that one of your posts breaks the guidelines: a strike at once and a notice. */
export function demoHiddenByReport(postId: string, category: string, reason: string, kind: ModerationNotice["kind"] = "post_hidden") {
  const data = load();
  addStrike(data, postId, category, reason, "report");
  const id = `demo-notice-${crypto.randomUUID()}`;
  data.notices.push({
    id, kind, post_id: postId, category, reason, created_at: new Date().toISOString(), seen: false,
    link: kind === "post_hidden" ? `/profile/own/posts/${encodeURIComponent(postId)}?notice=${id}#posts` : "/?moderation=status",
  });
  save(data);
}

export function demoNoticesSeen(ids: string[]) {
  const data = load();
  for (const notice of data.notices) if (ids.includes(notice.id)) notice.seen = true;
  save(data);
}

/** The demo's one review request for a freeze: kept on the threat's strikes. */
export function demoFreezeReview() {
  const data = load();
  for (const strike of data.strikes) if (strike.category === "threat") strike.appeal ??= "pending";
  save(data);
}

export function demoAppeal(postId: string) {
  const data = load();
  for (const strike of data.strikes) if (strike.post_id === postId && !strike.appeal) strike.appeal = "pending";
  save(data);
}

/** Strikes and restrictions, computed like strikes.rs `standing` (30-day strikes; 2 pause; 3 suspend; a threat freezes). */
export function demoStanding(): ModerationStanding {
  const now = Date.now();
  const strikes = load().strikes.filter((strike) => new Date(strike.expires_at).getTime() > now);
  const n = strikes.length;
  // A threat freezes at once, whatever the count (strikes.rs `freeze`).
  const threat = strikes.find((strike) => strike.category === "threat");
  const suspended = n >= 3 || !!threat;
  const last = strikes.at(-1);
  const pauseUntil = n === 2 && last ? new Date(new Date(last.created_at).getTime() + 7 * DAY).toISOString() : null;
  const restrictions: ModerationStatement[] = suspended
    ? [statement("suspended", "", t("moderation.demoReasonSuspended"))]
    : pauseUntil ? [statement("public_pause", "", t("moderation.demoReasonPaused"))] : [];
  return {
    active_strikes: n,
    strikes,
    public_posts_until: suspended ? null : pauseUntil,
    suspended_until: suspended ? new Date(now + 30 * DAY).toISOString() : null,
    suspended,
    review_pending: suspended,
    freeze: threat ? { id: `demo-freeze-${threat.id}`, category: "threat", created_at: threat.created_at ?? "",
      review: threat.appeal ? "open" : null, can_request_review: !threat.appeal } : null,
    restrictions,
    next: n === 0 ? "warning" : n === 1 ? "public_pause" : "suspension",
    notices: load().notices.filter((notice) => now - new Date(notice.created_at).getTime() <= 30 * DAY),
  };
}
