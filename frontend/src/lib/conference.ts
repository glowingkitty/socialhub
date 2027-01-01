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
import { isOver } from "./joined";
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

export interface DayGroup { day: string; startsAt: string; sessions: EventItem[] }

/** Sessions grouped by day, in the order they start (at the same time by room, "to be announced" last). */
export function groupSchedule(sessions: readonly EventItem[], zone: string): DayGroup[] {
  const last = lastGrouped;
  if (last && last.zone === zone && last.sessions.length === sessions.length && last.sessions.every((session, index) => session === sessions[index])) return last.days;
  const days = new Map<string, DayGroup>();
  const ordered = sessions.filter((session) => session.startsAt).map((session) => ({ session, start: Date.parse(session.startsAt!), room: roomOf(session) }))
    .sort((a, b) => a.start - b.start || Number(a.room === null) - Number(b.room === null) || byName.compare(a.room ?? "", b.room ?? "") || byName.compare(a.session.title, b.session.title));
  for (const { session } of ordered) {
    const day = dayOf(session.startsAt!, zone);
    const group = days.get(day);
    if (group) group.sessions.push(session);
    else days.set(day, { day, startsAt: session.startsAt!, sessions: [session] });
  }
  lastGrouped = { sessions, zone, days: [...days.values()] };
  return lastGrouped.days;
}
/** The last grouped programme: a page that draws again asks for the same one. */
let lastGrouped: { sessions: readonly EventItem[]; zone: string; days: DayGroup[] } | undefined;
const byName = new Intl.Collator("en", { numeric: true });

/** The day the programme opens on: today, or the first day before it starts and once it is over. */
export const openingDay = (days: readonly DayGroup[], today: string) => (days.find((group) => group.day === today) ?? days[0])?.day;

/**
 * What a day's list shows: all of it, but today only what isn't over, with what still runs from the
 * evening before on top.
 */
export function shownOn(days: readonly DayGroup[], day: string | undefined, today: string, now: number): EventItem[] {
  const index = days.findIndex((group) => group.day === day);
  if (index < 0) return [];
  if (day !== today) return days[index].sessions;
  return [...(days[index - 1]?.sessions ?? []), ...days[index].sessions].filter((session) => !isOver(session, now));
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
