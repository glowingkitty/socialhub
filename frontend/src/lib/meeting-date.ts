import { t } from "./i18n";
import { formatDate, formatDateTime, locale } from "./i18n/format";

const dateOnly = /^\d{4}-\d{2}-\d{2}$/;

export type MeetingPrecision = "unset" | "year" | "month" | "exact";

export function meetingPrecision(value?: string): MeetingPrecision {
  if (!value) return "unset";
  if (/^\d{4}$/.test(value)) return "year";
  if (/^\d{4}-(0[1-9]|1[0-2])$/.test(value)) return "month";
  return "exact";
}

function partialDate(value?: string): string | undefined {
  const precision = meetingPrecision(value);
  if (precision === "year") return value;
  if (precision === "month") {
    const date = meetingDate(value + "-01");
    if (date) return formatDate(date, { month: "long", year: "numeric" });
  }
  return undefined;
}

function meetingDate(value?: string) {
  if (!value) return undefined;
  const result = new Date(dateOnly.test(value) ? `${value}T00:00:00` : value);
  return Number.isNaN(result.getTime()) ? undefined : result;
}

function calendarDay(date: Date) {
  return Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / 86_400_000;
}

/** When you met, as words: "June 2025", or `relative` ones that need no "in" ("yesterday", "last week"). */
export function meetingWhen(value?: string, now = new Date()): { text: string; relative: boolean } | null {
  const partial = partialDate(value);
  if (partial) return { text: partial, relative: false };
  const date = meetingDate(value);
  if (!date) return null;
  const days = calendarDay(now) - calendarDay(date);
  const relative = new Intl.RelativeTimeFormat(locale(), { numeric: "auto" });
  if (days >= 0 && days < 7) return { text: relative.format(-days, "day"), relative: true };
  if (days >= 7 && days < 28) return { text: relative.format(-Math.floor(days / 7), "week"), relative: true };
  return { text: formatDate(date, { month: "long", year: "numeric" }), relative: false };
}

export function meetingSummary(place: { name: string; date?: string }, now = new Date()): string {
  const when = meetingWhen(place.date, now);
  return when ? t("places.metAtWhen", { place: place.name, when: when.text }) : t("places.metAt", { place: place.name });
}

export function meetingDetail(value?: string): string {
  const partial = partialDate(value);
  if (partial) return partial;
  const date = meetingDate(value);
  if (!date || !value) return "";
  return dateOnly.test(value) ? formatDate(date, { dateStyle: "long" }) : formatDateTime(date, { dateStyle: "long", timeStyle: "short" });
}

export function localMeetingInput(value?: string): string {
  const date = meetingDate(value);
  if (!date) return "";
  return new Date(date.getTime() - date.getTimezoneOffset() * 60_000).toISOString().slice(0, 16);
}
