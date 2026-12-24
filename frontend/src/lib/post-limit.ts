/**
 * A posting limit in words: which one was reached and when posting works again. The core keeps what
 * the server says about it behind the code (`429: scheduled_day_full {"day":"2026-12-26","limit":10}`);
 * without a time in it no time is claimed. Apple counterpart: `PostLimitCopy` (PostLimit.swift).
 */
import { t } from "#lib/i18n";
import { formatDate, formatDateTime, formatTime } from "#lib/i18n/format";
import { errorCode } from "#lib/backend/errors";

type Facts = { day?: string; limit?: number; period?: string; quota?: string; resets_at?: string; retry_after?: number };

function facts(raw: string): Facts {
  try {
    return JSON.parse(/\{.*\}\s*$/s.exec(raw)?.[0] ?? "{}") as Facts;
  } catch {
    return {};
  }
}

/** The clock time today, or the date with it on another day. */
function when(at: Date, now: Date) {
  return at.toDateString() === now.toDateString() ? formatTime(at) : formatDateTime(at);
}

/** The server's quota days are UTC days. */
const dayMonth = (value: string) => formatDate(new Date(value), { day: "numeric", month: "long", timeZone: "UTC" });

/** The sentence for a refused post, or null when the error is no posting limit. */
export function postLimitMessage(error: unknown, now = new Date()): string | null {
  const raw = String((error as Error)?.message ?? error);
  const code = errorCode(error);
  const fact = facts(raw);
  const again = fact.retry_after ? when(new Date(now.getTime() + fact.retry_after * 1000), now) : null;
  switch (code) {
    case "scheduled_day_full":
      if (fact.period === "month" && fact.resets_at) return t("errors.limitMonthUsed", { day: dayMonth(fact.resets_at) });
      if (!fact.day) return t("schedule.dayFullError");
      return fact.limit && /^(posts|public_posts|private_posts)$/.test(fact.quota ?? "")
        ? t("errors.limitDayFull", { day: dayMonth(fact.day), limit: fact.limit })
        : t("errors.limitDayUsed", { day: dayMonth(fact.day) });
    case "scheduled_waiting_full":
      return fact.limit ? t("errors.limitWaiting", { limit: fact.limit }) : t("schedule.waitingFull");
    case "scheduled_too_fast":
      return again ? t("errors.limitScheduleSoon", { when: again }) : t("schedule.tooFast");
    case "post_rate_limited":
      return again ? t("errors.limitPostsSoon", { when: again }) : t("composer.errorRateLimited");
    case "daily_upload_limit":
      return again ? t("errors.limitUploadsUntil", { when: again }) : t("composer.quotaLimit");
  }
  // Another limit: say so without promising a time.
  return /^429\b/.test(raw) ? t("composer.quotaLimit") : null;
}
