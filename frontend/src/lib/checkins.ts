/**
 * Check-ins (docs/specs/check-ins.md): when "I'm here" is offered, what the People banner says,
 * who shows in "At 40C3 now" and in which order, and which received space check-ins a device
 * shows. Pure functions; nothing here sends a position anywhere. Apple: SocialHubKit/Checkins.swift.
 */
import type { EventItem, Person, SpaceItem } from "./types";
import { distanceMetres } from "./places";

/** Check-in opens this long before the start. */
export const EARLY_MS = 15 * 60_000;
/** A space check-in lasts at most this long. */
export const SPACE_MS = 3 * 3600_000;
/** "Near a saved space" (and the iOS geofence radius). */
export const NEAR_METRES = 150;
/** An event without an end counts as three hours long (like the Events list). */
const DEFAULT_LENGTH_MS = 3 * 3600_000;

export type CheckinAudience = "nobody" | "met" | "close";
export interface CheckinSettings {
  enabled: boolean;
  audience: CheckinAudience;
  notify: boolean;
  /** The first space check-in asked who to tell. */
  asked: boolean;
  /** Suggest check-ins near saved spaces (iOS geofences; web: when the app opens). */
  nearby: boolean;
  /** Saved spaces never suggested. */
  muted: string[];
}
export const DEFAULT_SETTINGS: CheckinSettings = { enabled: true, audience: "met", notify: false, asked: false, nearby: false, muted: [] };
/** The first ask preselects the strongest privacy. */
export const FIRST_ASK_AUDIENCE: CheckinAudience = "nobody";

export interface EventCheckin { eventId: string; endsAt: string }
export interface SpaceCheckin { spaceId: string; until: number; audience: CheckinAudience; notify: boolean }
/** A received space check-in (peer card): the space and when it ends. */
export interface PeerSpaceCheckin { s: string; u: number }

const startOf = (event: EventItem) => (event.startsAt ? new Date(event.startsAt).getTime() : NaN);
const endOf = (event: EventItem) =>
  event.endsAt ? new Date(event.endsAt).getTime() : startOf(event) + DEFAULT_LENGTH_MS;

/** The event a check-in belongs to: the parent of a sub-event (a conference talk), if known. */
export function checkinTarget(event: EventItem, events: EventItem[]): EventItem {
  if (!event.parentEventId) return event;
  return events.find((candidate) => candidate.id === event.parentEventId) ?? event;
}

/** Whether `now` is within an event's check-in window. */
export function windowOpen(event: EventItem, now: number): boolean {
  const start = startOf(event);
  return Number.isFinite(start) && now >= start - EARLY_MS && now < endOf(event);
}

/**
 * Events "I'm here" is offered for now: joined (Going) or Interested, the window open, counted
 * once per parent, soonest first. A talk you marked counts for its conference.
 */
export function offeredEvents(events: EventItem[], now: number): EventItem[] {
  const out = new Map<string, EventItem>();
  for (const event of events) {
    if (event.dummy || !(event.going || event.interested)) continue;
    const target = checkinTarget(event, events);
    if (out.has(target.id) || !windowOpen(target, now)) continue;
    out.set(target.id, target);
  }
  return [...out.values()].sort((a, b) => startOf(a) - startOf(b) || a.title.localeCompare(b.title));
}

/** The window the server gets for an event it can't read the time of (private or bundled). */
export function windowOf(event: EventItem): { starts_at: string; ends_at: string } | null {
  const start = startOf(event);
  if (!Number.isFinite(start)) return null;
  return { starts_at: new Date(start).toISOString(), ends_at: new Date(endOf(event)).toISOString() };
}

/** A saved, not muted space within [`NEAR_METRES`] of `at`, nearest first. */
export function nearSavedSpace(spaces: SpaceItem[], at: { latitude: number; longitude: number } | null | undefined,
  muted: string[]): SpaceItem | null {
  if (!at) return null;
  let best: { space: SpaceItem; metres: number } | null = null;
  for (const space of spaces) {
    if (!space.saved || space.dummy || muted.includes(space.id) || space.latitude == null || space.longitude == null) continue;
    const metres = distanceMetres(at, { latitude: space.latitude, longitude: space.longitude });
    if (metres <= NEAR_METRES && (!best || metres < best.metres)) best = { space, metres };
  }
  return best?.space ?? null;
}

export type Banner =
  | { kind: "event"; event: EventItem }
  | { kind: "space"; space: SpaceItem };

/**
 * The People banner: an event that is on (not checked in, not dismissed today) first, else a
 * saved space you're near. Nothing while checked in somewhere or with check-ins off.
 */
export function bannerFor(input: {
  settings: CheckinSettings;
  events: EventItem[];
  spaces: SpaceItem[];
  own: { event: EventCheckin | null; space: SpaceCheckin | null };
  near?: { latitude: number; longitude: number } | null;
  /** Ids dismissed with "Not now" today. */
  dismissed: string[];
  now: number;
}): Banner | null {
  const { settings, own, now } = input;
  if (!settings.enabled) return null;
  if (own.event && new Date(own.event.endsAt).getTime() > now) return null;
  const event = offeredEvents(input.events, now).find((e) => !input.dismissed.includes(e.id));
  if (event) return { kind: "event", event };
  if (own.space && own.space.until > now) return null;
  if (!settings.nearby) return null;
  const space = nearSavedSpace(input.spaces, input.near, settings.muted);
  return space && !input.dismissed.includes(space.id) ? { kind: "space", space } : null;
}

/** The day key "Not now" lasts for (local time): dismissing only covers today. */
export function dismissDay(now: number): string {
  const date = new Date(now);
  return `${date.getFullYear()}-${date.getMonth() + 1}-${date.getDate()}`;
}

/**
 * "At 40C3 now": people you've met first, then by how many interests you share, then the order the
 * server gave (who checked in first).
 */
export function orderHere<T extends { met: boolean }>(people: T[], shared: (person: T) => number): T[] {
  return people.map((person, index) => ({ person, index, score: shared(person) }))
    .sort((a, b) => Number(b.person.met) - Number(a.person.met) || b.score - a.score || a.index - b.index)
    .map(({ person }) => person);
}

/** Received space check-ins a device shows: running, at a space it saved, not muted. */
export function visibleSpaceCheckins(received: Record<string, PeerSpaceCheckin>, saved: Set<string>,
  muted: string[], now: number): Record<string, PeerSpaceCheckin> {
  const out: Record<string, PeerSpaceCheckin> = {};
  for (const [peer, entry] of Object.entries(received)) {
    if (typeof entry?.s !== "string" || typeof entry.u !== "number") continue;
    if (entry.u > now && saved.has(entry.s) && !muted.includes(entry.s)) out[peer] = entry;
  }
  return out;
}

/** Received check-ins grouped by space, for one "At <space> now" section each. */
export function bySpace(visible: Record<string, PeerSpaceCheckin>): Map<string, string[]> {
  const out = new Map<string, string[]>();
  for (const [peer, entry] of Object.entries(visible)) out.set(entry.s, [...(out.get(entry.s) ?? []), peer]);
  return out;
}

/** People in an "At … now" section (for the type checker: a Person plus `met`). */
export type HerePerson = Person & { met: boolean };
