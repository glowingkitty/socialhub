/**
 * The time chosen for a post in the composer (docs/specs/posting.md "Scheduling"): within the
 * next 30 days, at least a minute ahead. Inputs are the browser's local date and time.
 */
import { formatDateTime } from "./i18n/format";

const DAY = 86_400_000;
export const SCHEDULE_MAX_MS = 30 * DAY;

const pad = (n: number) => String(n).padStart(2, "0");

/** "2026-12-25" and "15:00" in this device's time zone. */
export function splitLocal(at: Date): { date: string; time: string } {
  return { date: `${at.getFullYear()}-${pad(at.getMonth() + 1)}-${pad(at.getDate())}`, time: `${pad(at.getHours())}:${pad(at.getMinutes())}` };
}

export function joinLocal({ date, time }: { date: string; time: string }): Date | null {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !/^\d{2}:\d{2}$/.test(time)) return null;
  const at = new Date(`${date}T${time}`);
  return Number.isNaN(at.getTime()) ? null : at;
}

/** A sensible first suggestion: the next full hour that is at least an hour away. */
export function defaultScheduleTime(now: Date): Date {
  const at = new Date(now.getTime() + 60 * 60_000);
  at.setMinutes(at.getMinutes() > 0 ? 60 : 0, 0, 0);
  return at;
}

/** The time when it can be used: more than a minute ahead and at most 30 days away. */
export function clampScheduleTime(at: Date, now: Date): Date | null {
  const ms = at.getTime() - now.getTime();
  return ms > 60_000 && ms <= SCHEDULE_MAX_MS ? at : null;
}

/** "Fri 25 Dec, 15:00" for the card above Post. */
export function scheduleLabel(at: string): string {
  return formatDateTime(at, { weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
}
