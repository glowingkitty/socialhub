/**
 * Plain-language moderation wording shared by the hidden-post notice, Settings → Moderation status
 * and the in-app banner (docs/specs/posting.md "Strikes"; owner decisions, 30 Nov 2026). Strikes
 * are private: nothing here is shown in the composer, on posts or on the profile.
 */
import type { ModerationStanding } from "./backend/types";
import { language, t, type MessageKey, type MessageParams } from "./i18n";
import { locale } from "./i18n/format";

/** A message key without placeholders (usable as `t(key)` when kept in data). */
export type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];

/**
 * A date (and time) in the UI language, with `Intl` options. English keeps British day-month
 * order (the UI has always shown "30 Nov 2026, 09:12"; tests read it); other languages use their own.
 */
export function dayFirstDate(value: string | number | Date, options: Intl.DateTimeFormatOptions) {
  return new Intl.DateTimeFormat(language() === "en" ? "en-GB" : locale(), options).format(new Date(value)); // i18n-ignore: locale code
}

/**
 * "11 December 2026" in the UI language (English keeps the day-month order the UI has always
 * used). `withYear: false` gives "1 December".
 */
export function longDate(value: string | number | Date | null | undefined, { withYear = true, timeZone }: { withYear?: boolean; timeZone?: string } = {}) {
  if (value === null || value === undefined || value === "") return "";
  const options: Intl.DateTimeFormatOptions = { day: "numeric", month: "long", ...(withYear ? { year: "numeric" } : {}), ...(timeZone ? { timeZone } : {}) };
  return dayFirstDate(value, options);
}

/** Community Guidelines categories, as the composer and the notices name them (lowercase). */
const CATEGORY_KEYS: Record<string, PlainKey> = {
  threat: "moderation.categoryThreat",
  hate: "moderation.categoryHate",
  harassment: "moderation.categoryHarassment",
  violence: "moderation.categoryViolence",
  sexual: "moderation.categorySexual",
  child_safety: "moderation.categoryChildSafety",
  self_harm: "moderation.categorySelfHarm",
  disinformation: "moderation.categoryDisinformation",
  toxic: "moderation.categoryToxic",
  spam: "moderation.categorySpam",
};
/** The guideline a flagged item breaks, in plain words ("content that isn’t allowed" when unknown). */
export function categoryLabel(category: string | undefined) {
  return t((category && CATEGORY_KEYS[category]) || "moderation.categoryOther");
}

/** What the account's active strikes lead to next (the server's `next_step`, else the same rule). */
export function nextStepText(standing: ModerationStanding | null | undefined) {
  if (!standing) return "";
  if (standing.next_step !== undefined) return standing.next_step;
  const n = standing.active_strikes;
  if (n <= 0) return "";
  if (n === 1) return t("moderation.nextStepFirst");
  if (n === 2) return t("moderation.nextStepSecond");
  return t("moderation.nextStepSuspended");
}

/** The rules in a few lines, for Settings → Moderation status. */
export const MODERATION_RULES: PlainKey[] = [
  "moderation.ruleWarning",
  "moderation.ruleSecond",
  "moderation.ruleThird",
  "moderation.ruleAttempts",
  "moderation.ruleFreeze",
];

/** Where a strike came from, in plain words. */
export function strikeSource(source: string | undefined, attempts?: number) {
  if (source === "report") return t("moderation.sourceReport");
  if (source === "message") return t("moderation.sourceMessage");
  if (source === "tag") return t("moderation.sourceTag");
  if (source === "attempt") return attempts && attempts > 1 ? t("moderation.sourceAttempts", { count: attempts }) : t("moderation.sourceAttemptThreat");
  return "";
}
