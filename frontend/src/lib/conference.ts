/**
 * Conferences (docs/specs/conference-schedules.md): the schedule's grouping, the star rule for
 * sessions and loading a parent's programme from the server. The browser-local demo keeps its
 * built-in 40C3 snapshot (conference-schedule.ts); the real backend never uses it.
 */
import { backend } from "./backend";
import { conferenceCache, sessionCache } from "./conference-cache";
import { congressEvents } from "./conference-schedule";
import { applyMarksTo } from "./join-state";
import { demo } from "./demo";
import { changed } from "./store";
import type { ConferenceSummary, EventItem } from "./types";

/** The day a session is on, in the conference's time zone ("2026-12-27"). */
export function dayOf(startsAt: string, zone: string): string {
  let format = dayFormats.get(zone);
  if (!format) dayFormats.set(zone, format = new Intl.DateTimeFormat("en-CA", { dateStyle: "short", timeZone: zone }));
  return format.format(new Date(startsAt));
}
/** Making a formatter costs far more than using it, and a programme has over a thousand sessions. */
const dayFormats = new Map<string, Intl.DateTimeFormat>();

export interface RoomGroup { room: string | null; sessions: EventItem[] }
export interface DayGroup { day: string; startsAt: string; rooms: RoomGroup[] }

/** Sessions grouped by day, then by room (named rooms A–Z, "to be announced" last); sessions in time order. */
export function groupSchedule(sessions: readonly EventItem[], zone: string): DayGroup[] {
  const last = lastGrouped;
  if (last && last.zone === zone && last.sessions.length === sessions.length && last.sessions.every((session, index) => session === sessions[index])) return last.days;
  const days = groupSessions(sessions, zone);
  lastGrouped = { sessions, zone, days };
  return days;
}
/** The last grouped programme: a page that draws again asks for the same one. */
let lastGrouped: { sessions: readonly EventItem[]; zone: string; days: DayGroup[] } | undefined;

function groupSessions(sessions: readonly EventItem[], zone: string): DayGroup[] {
  const days = new Map<string, DayGroup>();
  const ordered = sessions.filter((session) => session.startsAt)
    .sort((a, b) => a.startsAt!.localeCompare(b.startsAt!) || a.title.localeCompare(b.title));
  for (const session of ordered) {
    const day = dayOf(session.startsAt!, zone);
    const group = days.get(day) ?? { day, startsAt: session.startsAt!, rooms: [] };
    days.set(day, group);
    const room = roomOf(session);
    const rooms = group.rooms.find((entry) => entry.room === room);
    if (rooms) rooms.sessions.push(session);
    else group.rooms.push({ room, sessions: [session] });
  }
  for (const group of days.values()) {
    group.rooms.sort((a, b) => (a.room === null ? 1 : 0) - (b.room === null ? 1 : 0) || (a.room ?? "").localeCompare(b.room ?? ""));
  }
  return [...days.values()];
}

/** The room a session is in, or `null` (shown as "Room to be announced"). */
export const roomOf = (session: EventItem): string | null => (session.room || session.venue || "").trim() || null;

const parentOf = (event: EventItem): EventItem | undefined => {
  if (!event.parentEventId) return undefined;
  return [...demo.events, ...congressEvents].find((item) => item.id === event.parentEventId);
};

/** A session can be starred (Interested or Going) once its conference is marked; a mark already set can always be removed. */
export function starLocked(event: EventItem): boolean {
  if (!event.parentEventId || !event.conference) return false;
  if (event.going || event.interested) return false;
  const parent = parentOf(event);
  return !(parent && (parent.going || parent.interested));
}

/** The conference name for "Mark {name} as Going or Interested first…". */
export const conferenceLabel = (event: EventItem): string =>
  event.conference?.shortName || parentOf(event)?.title || event.conference?.name || "";

/** Remembers sessions the server sent (marks applied) so the page, the marks and the search can find them. */
export function rememberSessions(sessions: readonly EventItem[], conference?: ConferenceSummary) {
  for (const session of sessions) {
    applyMarksTo(session);
    sessionCache.set(session.id, session);
  }
  if (conference) conferenceCache.set(conference.parentEventId, conference);
  changed();
}

const loading = new Map<string, Promise<void>>();
/** Loads a parent event's programme from the server (once at a time per parent). */
export function loadSchedule(parentId: string): Promise<void> {
  const api = backend().events;
  if (!api?.schedule) return Promise.resolve();
  const pending = loading.get(parentId) ?? api.schedule(parentId).then(({ conference, sessions }) => {
    // Sessions that left the programme disappear with the new copy.
    for (const [id, session] of sessionCache) if (session.parentEventId === parentId && !sessions.some((s) => s.id === id)) sessionCache.delete(id);
    rememberSessions(sessions, conference);
  }).finally(() => loading.delete(parentId));
  loading.set(parentId, pending);
  return pending;
}
