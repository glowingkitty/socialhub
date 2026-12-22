/**
 * Joined events and saved spaces (docs/specs/events-projects.md "Joining"): what is upcoming,
 * how the Events and Spaces lists order and pin, and when reminders fire. Pure functions.
 * Apple: SocialHubKit/Joined.swift.
 */
import type { EventItem, GeoPoint, SpaceItem } from "./types";

/** "My upcoming events" shows this many before "Show all". */
export const UPCOMING_SHOWN = 3;

export type StartOf = (event: EventItem) => number;
const startsAt: StartOf = (event) => (event.startsAt ? new Date(event.startsAt).getTime() : Infinity);
const endOf = (event: EventItem, start: StartOf) =>
  event.endsAt ? new Date(event.endsAt).getTime() : start(event) + 3 * 3600_000;

/** Going first, then interested, then the rest. */
const rank = (event: EventItem) => (event.going ? 0 : event.interested ? 1 : 2);

/** Events you're going to or interested in that aren't over: going first, then interested, soonest first. */
export function upcomingJoined(events: EventItem[], now: number, start: StartOf = startsAt): EventItem[] {
  return events
    .filter((event) => (event.going || event.interested) && !event.dummy && !(endOf(event, start) <= now))
    .sort((a, b) => rank(a) - rank(b) || start(a) - start(b) || a.title.localeCompare(b.title));
}

/** It ended before `now` (no end: three hours after the start; no start: never). */
export function isOver(event: EventItem, now: number, start: StartOf = startsAt): boolean {
  return endOf(event, start) <= now;
}

/** Newest first; the same start falls back to the title. */
const newestFirst = (start: StartOf) => (a: EventItem, b: EventItem) => start(b) - start(a) || a.title.localeCompare(b.title);

/** The first entry of each id (the live list before the device's history). */
export function uniqueEvents(events: EventItem[]): EventItem[] {
  const seen = new Set<string>();
  return events.filter((event) => !seen.has(event.id) && !!seen.add(event.id));
}

/** Your past events: the ones you went to, were interested in or host (`mine`), newest first. */
export function pastJoined(events: EventItem[], now: number, start: StartOf = startsAt,
  mine: (event: EventItem) => boolean = (event) => !!event.own): EventItem[] {
  return uniqueEvents(events)
    .filter((event) => !event.dummy && (event.going || event.interested || mine(event)) && isOver(event, now, start))
    .sort(newestFirst(start));
}

/** A profile's events: upcoming (in the given order) and past (newest first). */
export function splitByTime(events: EventItem[], now: number, start: StartOf = startsAt): { upcoming: EventItem[]; past: EventItem[] } {
  const list = uniqueEvents(events);
  return {
    upcoming: list.filter((event) => !isOver(event, now, start)),
    past: list.filter((event) => isOver(event, now, start)).sort(newestFirst(start)),
  };
}

/** At most this many events stay on the device for "Past" (event-history.ts). */
export const HISTORY_LIMIT = 200;

/**
 * The device's event history after a fresh list: a fresh copy replaces the kept one, an event
 * you no longer answered or host leaves, the rest stays (the server drops events once they end).
 * Newest first, at most HISTORY_LIMIT.
 */
export function keepHistory<T extends { id: string }>(kept: T[], fresh: T[], keep: (item: T) => boolean,
  start: (item: T) => number): T[] {
  const byId = new Map(kept.map((item) => [item.id, item]));
  for (const item of fresh) {
    if (keep(item)) byId.set(item.id, item);
    else byId.delete(item.id);
  }
  const at = (item: T) => (Number.isFinite(start(item)) ? start(item) : -Infinity);
  return [...byId.values()].sort((a, b) => at(b) - at(a)).slice(0, HISTORY_LIMIT);
}

/** "Events nearby": going ones first, then interested, the rest by date. Place grouping keeps this order. */
export function joinedFirst(events: EventItem[], start: StartOf = startsAt): EventItem[] {
  return [...events].sort((a, b) => rank(a) - rank(b) || start(a) - start(b) || a.title.localeCompare(b.title));
}

/** "Spaces nearby": saved ones first, then by distance from `from` (unknown last). */
export function savedFirst(spaces: SpaceItem[], from: GeoPoint | undefined,
  pointOf: (space: SpaceItem) => GeoPoint | undefined, distance: (a: GeoPoint, b: GeoPoint) => number): SpaceItem[] {
  const far = new Map(spaces.map((space) => {
    const point = pointOf(space);
    return [space.id, from && point ? distance(from, point) : Infinity];
  }));
  // `Infinity - Infinity` is NaN, so equal distances fall through to the given order.
  return [...spaces].sort((a, b) => Number(b.saved) - Number(a.saved) || (far.get(a.id)! - far.get(b.id)!) || 0);
}

/** `time`/`endTime`: the start and end as shown ("14:00", "18:00"). */
export interface EventReminder { id: string; eventId: string; kind: "morning" | "soon"; at: number; title: string; time: string; endTime: string; place: string; interested: boolean }

/** The venue's name, and only for what is public anyway: a lock screen shows it. */
export function reminderPlace(event: EventItem): string {
  const open = !event.audience || event.audience === "public";
  return open && !event.addressHidden && !event.body?.online ? event.venue : "";
}

const MORNING_HOUR = 8;
const SOON_MS = 3600_000;

/**
 * Two reminders per going event: at 08:00 local on its day (left out when the event starts
 * before 09:30, where the hour-before one says enough) and an hour before. An interested event
 * gets one softer reminder: the morning one (the hour-before one when it starts early).
 * Past ones are left out.
 */
export function planReminders(events: EventItem[], now: number, timeOf: (at: number) => string): EventReminder[] {
  return upcomingJoined(events, now).flatMap((event) => {
    const start = startsAt(event);
    if (!Number.isFinite(start)) return [];
    const morning = new Date(start);
    morning.setHours(MORNING_HOUR, 0, 0, 0);
    const base = { eventId: event.id, title: event.title, time: timeOf(start), endTime: timeOf(endOf(event, startsAt)), place: reminderPlace(event), interested: !event.going };
    const early = start - morning.getTime() < 1.5 * SOON_MS;
    const both = [
      ...(early ? [] : [{ ...base, id: `event-${event.id}-morning`, kind: "morning" as const, at: morning.getTime() }]),
      { ...base, id: `event-${event.id}-soon`, kind: "soon" as const, at: start - SOON_MS },
    ];
    return (event.going ? both : both.slice(0, 1)).filter((reminder) => reminder.at > now);
  }).sort((a, b) => a.at - b.at);
}
