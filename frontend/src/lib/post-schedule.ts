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

/** One-tap times: this evening (20:00, later 22:00, then none) and tomorrow morning at 9:00. */
export function suggestedTimes(now: Date): { tonight: Date | null; tomorrow: Date } {
  const at = (days: number, hour: number) => new Date(now.getFullYear(), now.getMonth(), now.getDate() + days, hour);
  return { tonight: [at(0, 20), at(0, 22)].find((time) => time.getTime() - now.getTime() > 5 * 60_000) ?? null, tomorrow: at(1, 9) };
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

/** How close two of your own posts may go out before the schedule sheet points it out (owner,
 * 23 Dec 2026). One shared number; Apple: PostSchedule.collisionWindow. */
export const POST_SPACING_MS = 2 * 60 * 60_000;

/** One of your own posts near a chosen time: scheduled, or published in the last 2 hours. */
export interface NearbyPost { id: string; at: string; text: string; thumbnail?: string; audience?: string; channels?: string[] }

export interface Collision {
  closest: NearbyPost;
  /** Minutes between the chosen time and the closest post (0 is the same minute). */
  apartMinutes: number;
  others: number;
  sameMinute: boolean;
  /** The first free time after the chosen one, POST_SPACING_MS from every nearby post. */
  suggestion: Date | null;
}

const minute = (ms: number) => Math.floor(ms / 60_000);

/** Posts within 2 hours of `at` (the post being moved, `self`, never counts). Only informs. */
export function scheduleCollision(at: Date, posts: NearbyPost[], now: Date, self?: string): Collision | null {
  const near = posts
    .filter((post) => post.id !== self)
    .map((post) => ({ post, time: Date.parse(post.at) }))
    .filter(({ time }) => Number.isFinite(time) && time >= now.getTime() - POST_SPACING_MS && Math.abs(time - at.getTime()) < POST_SPACING_MS)
    .sort((a, b) => Math.abs(a.time - at.getTime()) - Math.abs(b.time - at.getTime()) || a.time - b.time);
  if (!near.length) return null;
  const closest = near[0];
  return {
    closest: closest.post,
    apartMinutes: Math.abs(minute(closest.time) - minute(at.getTime())),
    others: near.length - 1,
    sameMinute: minute(closest.time) === minute(at.getTime()),
    suggestion: freeTimeAfter(at, posts, now, self),
  };
}

/** The nearest time at or after `at` that is 2 hours from every own post, on a full 5 minutes,
 * still within 30 days. */
export function freeTimeAfter(at: Date, posts: NearbyPost[], now: Date, self?: string): Date | null {
  const times = posts.filter((post) => post.id !== self).map((post) => Date.parse(post.at)).filter(Number.isFinite).sort((a, b) => a - b);
  let candidate = at.getTime();
  for (const time of times) {
    if (Math.abs(time - candidate) < POST_SPACING_MS) candidate = time + POST_SPACING_MS;
  }
  const step = 5 * 60_000;
  candidate = Math.ceil(candidate / step) * step;
  // A later post may sit in the new gap: check again until it is clear.
  for (let guard = 0; guard < times.length && times.some((time) => Math.abs(time - candidate) < POST_SPACING_MS); guard++) {
    const blocking = times.filter((time) => Math.abs(time - candidate) < POST_SPACING_MS).at(-1)!;
    candidate = Math.ceil((blocking + POST_SPACING_MS) / step) * step;
  }
  return clampScheduleTime(new Date(candidate), now);
}

/** Whether the day of `at` (UTC day, as the quota counts) already has `limit` posts going out. */
export function dayFull(at: Date, posts: NearbyPost[], limit: number | null | undefined, self?: string): boolean {
  if (!limit) return false;
  const day = at.toISOString().slice(0, 10);
  return posts.filter((post) => post.id !== self && new Date(post.at).toISOString().slice(0, 10) === day).length >= limit;
}
