/**
 * Locale-aware dates, times, relative times, numbers, lists and durations (docs/i18n.md).
 * Always use these (or `t()` with a preformatted value) instead of `toLocale*String()` with a
 * fixed locale or hand-built English date text. The Apple app uses `L10n.locale` with Foundation
 * formatters (`L10nFormat.swift`) for the same output.
 */
import { language } from "./index";

const cache = new Map<string, Intl.DateTimeFormat | Intl.NumberFormat | Intl.RelativeTimeFormat | Intl.ListFormat>();
function cached<T extends Intl.DateTimeFormat | Intl.NumberFormat | Intl.RelativeTimeFormat | Intl.ListFormat>(kind: string, options: object, make: (locale: string) => T): T {
  const tag = locale();
  const key = `${tag}|${kind}|${JSON.stringify(options)}`;
  let value = cache.get(key) as T | undefined;
  if (!value) {
    value = make(tag);
    cache.set(key, value);
  }
  return value;
}

/** The BCP 47 locale for formatting: the UI language with the browser's region when it matches (`de-AT`). */
export function locale(): string {
  const lang = language();
  const list = typeof navigator === "undefined" ? [] : navigator.languages ?? [navigator.language];
  const regional = list.find((tag) => tag?.toLowerCase().split(/[-_]/)[0] === lang && /[-_]/.test(tag));
  return regional ?? lang;
}

type DateInput = Date | number | string;
const toDate = (value: DateInput) => (value instanceof Date ? value : new Date(value));

export function formatDate(value: DateInput, options: Intl.DateTimeFormatOptions = { dateStyle: "medium" }): string {
  return cached("date", options, (l) => new Intl.DateTimeFormat(l, options)).format(toDate(value));
}
export function formatTime(value: DateInput, options: Intl.DateTimeFormatOptions = { timeStyle: "short" }): string {
  return cached("date", options, (l) => new Intl.DateTimeFormat(l, options)).format(toDate(value));
}
export function formatDateTime(value: DateInput, options: Intl.DateTimeFormatOptions = { dateStyle: "medium", timeStyle: "short" }): string {
  return cached("date", options, (l) => new Intl.DateTimeFormat(l, options)).format(toDate(value));
}
export function formatDateRange(start: DateInput, end: DateInput, options: Intl.DateTimeFormatOptions = { dateStyle: "medium", timeStyle: "short" }): string {
  return (cached("date", options, (l) => new Intl.DateTimeFormat(l, options)) as Intl.DateTimeFormat).formatRange(toDate(start), toDate(end));
}
export function formatNumber(value: number, options: Intl.NumberFormatOptions = {}): string {
  return cached("number", options, (l) => new Intl.NumberFormat(l, options)).format(value);
}
/** "a, b and c" in the UI language. */
export function formatList(items: string[], options: Intl.ListFormatOptions = { type: "conjunction" }): string {
  return cached("list", options, (l) => new Intl.ListFormat(l, options)).format(items);
}

const UNITS: [Intl.RelativeTimeFormatUnit, number][] = [["year", 31536000], ["month", 2592000], ["week", 604800], ["day", 86400], ["hour", 3600], ["minute", 60], ["second", 1]];
/**
 * "3 min ago", "in 2 days", "yesterday". `style: "short"` gives "3 min ago" in English.
 * Under a minute it says "now" (numeric: "auto" in the UI language).
 */
export function formatRelative(value: DateInput, now: DateInput = Date.now(), options: Intl.RelativeTimeFormatOptions = { numeric: "auto", style: "short" }): string {
  const seconds = Math.round((toDate(value).getTime() - toDate(now).getTime()) / 1000);
  const format = cached("relative", options, (l) => new Intl.RelativeTimeFormat(l, options)) as Intl.RelativeTimeFormat;
  if (Math.abs(seconds) < 45) return format.format(0, "second");
  for (const [unit, size] of UNITS) {
    if (Math.abs(seconds) >= size || unit === "second") return format.format(Math.round(seconds / size), unit);
  }
  return format.format(0, "second");
}
/** A relative unit count as the UI language says it ("3 Min.", "2 h"), without "ago". */
export function formatUnit(value: number, unit: "second" | "minute" | "hour" | "day" | "week" | "month" | "year", unitDisplay: "long" | "short" | "narrow" = "short"): string {
  const options: Intl.NumberFormatOptions = { style: "unit", unit, unitDisplay };
  return cached("number", options, (l) => new Intl.NumberFormat(l, options)).format(value);
}
/** A clock-style duration for media and calls: 0:07, 3:25, 1:02:03 (same in every language). */
export function formatClock(totalSeconds: number): string {
  const s = Math.max(0, Math.floor(totalSeconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = String(s % 60).padStart(2, "0");
  return h ? `${h}:${String(m).padStart(2, "0")}:${sec}` : `${m}:${sec}`;
}
/** A spoken duration: "1 hr, 5 min" / "1 Std., 5 Min." (Intl.DurationFormat where available). */
export function formatDuration(totalSeconds: number, style: "long" | "short" | "narrow" = "short"): string {
  const s = Math.max(0, Math.round(totalSeconds));
  const parts = { hours: Math.floor(s / 3600), minutes: Math.floor((s % 3600) / 60), seconds: s % 60 };
  const DurationFormat = (Intl as unknown as { DurationFormat?: new (l: string, o: object) => { format(d: object): string } }).DurationFormat;
  if (DurationFormat) return new DurationFormat(locale(), { style }).format(parts.hours || parts.minutes ? { hours: parts.hours, minutes: parts.minutes } : { seconds: parts.seconds });
  const items: string[] = [];
  if (parts.hours) items.push(formatUnit(parts.hours, "hour", style));
  if (parts.minutes || (!parts.hours && !parts.seconds)) items.push(formatUnit(parts.minutes, "minute", style));
  if (!parts.hours && !parts.minutes && parts.seconds) items.push(formatUnit(parts.seconds, "second", style));
  return formatList(items, { type: "unit", style });
}
