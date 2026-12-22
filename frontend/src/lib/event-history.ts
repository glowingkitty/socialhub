/**
 * Past events, local-first (docs/specs/events-projects.md "Past events"). The server lists an
 * event only until it ends, so "Past" (a profile's Events tab, My events) reads what this device
 * kept: the events you answered (going, interested) or host, as they were last shown.
 *
 * - Accounts: kept inside the sealed offline feed record (`socialhub-feed-v1`, feed-cache.ts,
 *   AES-GCM under a non-extractable key), never in the clear; cleared with it on sign-out,
 *   account deletion and "Remove this device's data". At most HISTORY_LIMIT events, newest first.
 * - Demo: the sample's own past events (fixtures.ts `pastEvents`).
 *
 * Apple: AppModel `eventHistory`, kit FeedSnapshot `history`, Joined.swift.
 */
import { REAL_BACKEND } from "./backend/mode";
import { pastEvents as samplePast } from "./fixtures";
import { DEMO_TODAY, eventDate } from "./list-groups";
import { keepHistory } from "./joined";
import { observable } from "./store";
import type { EventItem } from "./types";

export const eventHistory = observable({ events: (REAL_BACKEND ? [] : samplePast) as EventItem[] });

/** Now for event times: the demo's fixed day, or the clock for accounts. */
export const eventClock = (): number => (REAL_BACKEND ? Date.now() : DEMO_TODAY.getTime());

/** When an event starts: its stored time, or the demo's "Fri, Oct 23" + "18:00–21:00". */
export const eventStart = (event: EventItem): number =>
  event.startsAt ? new Date(event.startsAt).getTime() : eventDate(event.date, event.time)?.getTime() ?? Infinity;

/** Yours to keep: you answered it or host it (`me` is the account's person id). */
export const keptEvent = (me: string) => (event: EventItem) =>
  !event.dummy && (event.going || !!event.interested || !!event.own || (!!event.hostId && event.hostId === me));

/** After a fresh events list (accounts): what the device keeps for "Past". */
export function rememberEvents(fresh: EventItem[], me: string) {
  const next = keepHistory(eventHistory.events, fresh, keptEvent(me), eventStart);
  if (JSON.stringify(next) !== JSON.stringify(eventHistory.events)) eventHistory.events = next;
}

/** Restored from the sealed feed record, or emptied on sign-out. */
export function setEventHistory(events: EventItem[]) {
  eventHistory.events = events;
}

/** Everything known about events: the live list first, then what only this device kept. */
export const knownEvents = (current: EventItem[]): EventItem[] => [...current, ...eventHistory.events];
