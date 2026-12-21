import { t } from "./i18n";
import { formatDate, formatTime, locale } from "./i18n/format";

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

export function meetingSummary(place: { name: string; date?: string }, now = new Date()): string {
  const partial = partialDate(place.date);
  if (partial) return t("places.metAtWhen", { place: place.name, when: partial });
  const date = meetingDate(place.date);
  if (!date) return t("places.metAt", { place: place.name });
  const days = calendarDay(now) - calendarDay(date);
  const relative = new Intl.RelativeTimeFormat(locale(), { numeric: "auto" });
  const when = days >= 0 && days < 7
    ? relative.format(-days, "day")
    : days >= 7 && days < 28
      ? relative.format(-Math.floor(days / 7), "week")
      : formatDate(date, { month: "long", year: "numeric" });
  return t("places.metAtWhen", { place: place.name, when });
}

export function meetingDetail(value?: string): string {
  const partial = partialDate(value);
  if (partial) return partial;
  const date = meetingDate(value);
  if (!date || !value) return "";
  // "10 December 2026 · 22:31" (the locale's own order for the date, the time after a dot).
  return dateOnly.test(value) ? formatDate(date, { dateStyle: "long" }) : `${formatDate(date, { dateStyle: "long" })} · ${formatTime(date)}`;
}

export function localMeetingInput(value?: string): string {
  const date = meetingDate(value);
  if (!date) return "";
  return new Date(date.getTime() - date.getTimezoneOffset() * 60_000).toISOString().slice(0, 16);
}
