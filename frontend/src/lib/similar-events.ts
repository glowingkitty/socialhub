/**
 * "Is it one of these?" when publishing an event for everyone (docs/specs/events-projects.md
 * "Duplicate check"): upcoming public events of other people whose title shares a word with the
 * new one's, around its start and near its place. Nothing is searched while typing.
 *
 * Accounts ask the server (`GET /events/similar` through the core, `/public/events/similar`
 * signed out); this file holds the shared wording and timing and the same rules for the demo's
 * browser-local events. Server: crates/socialhub-server/src/gatherings.rs `similar_ids`.
 * Apple: SocialHubKit SimilarEvents.
 */
import type { PlainKey } from "./gatherings";
import type { EventItem } from "./types";

/** Shorter titles are not compared. */
export const SIMILAR_MIN_CHARS = 3;
/** Publishing waits at most this long for the answer. */
export const SIMILAR_WAIT_MS = 2000;
/** At most this many suggestions. */
export const SIMILAR_MAX = 5;
/** A suggestion overlaps this window around the chosen start. */
export const SIMILAR_WINDOW_MS = 24 * 60 * 60 * 1000;
/** A suggestion with a map point lies within this distance of the chosen one. */
export const SIMILAR_RADIUS_M = 10_000;

/** Wording (keys; `t()` them when rendering). */
export const SIMILAR_HEADING: PlainKey = "events.similarHeading";
export const SIMILAR_HINT: PlainKey = "events.similarHint";
export const SIMILAR_DISMISS: PlainKey = "events.similarDismiss";

/** The event about to be published. `point`: its place, unless it is online. */
export interface SimilarQuery {
  title: string;
  startsAt?: string;
  point?: { lat_e6: number; lon_e6: number };
}

const STOPWORDS = new Set([
  "the", "and", "for", "with", "our", "your", "you", "from", "into", "der", "die", "das", "und",
  "mit", "für", "von", "les", "des", "une", "con", "por", "del", "los", "las",
]);

/** Lowercase letter/digit words of 3+ characters, no stopwords, at most six, each once. */
export function similarWords(title: string): string[] {
  const out: string[] = [];
  for (const word of title.toLowerCase().split(/[^\p{L}\p{N}]+/u)) {
    if ([...word].length >= 3 && !STOPWORDS.has(word) && !out.includes(word)) out.push(word);
    if (out.length === 6) break;
  }
  return out;
}

/** Whether the composer should search: 3+ characters and at least one meaningful word. */
export const shouldSearchSimilar = (title: string) => title.trim().length >= SIMILAR_MIN_CHARS && similarWords(title).length > 0;

function metres(a: { latitude: number; longitude: number }, b: { latitude: number; longitude: number }) {
  const rad = Math.PI / 180;
  const dLat = (b.latitude - a.latitude) * rad;
  const dLon = (b.longitude - a.longitude) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.latitude * rad) * Math.cos(b.latitude * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.min(1, Math.sqrt(h)));
}

/**
 * The demo's suggestions from `events` (the server's rules): public, not one's own, not over,
 * sharing a title word; overlapping a day around the chosen start and within 10 km of the chosen
 * point when those are known (sample events without times or points are kept). Best first: most
 * shared words, then the closest start, then the nearest place.
 */
export function similarEvents(events: EventItem[], query: SimilarQuery, now = new Date()): EventItem[] {
  if (!shouldSearchSimilar(query.title)) return [];
  const words = similarWords(query.title);
  const start = query.startsAt ? Date.parse(query.startsAt) : NaN;
  const point = query.point ? { latitude: query.point.lat_e6 / 1e6, longitude: query.point.lon_e6 / 1e6 } : null;
  const ranked: { event: EventItem; shared: number; apart: number; distance: number }[] = [];
  for (const event of events) {
    if (event.own || event.hostId === "me" || (event.audience && event.audience !== "public") || event.status) continue;
    const begins = event.startsAt ? Date.parse(event.startsAt) : NaN;
    const ends = event.endsAt ? Date.parse(event.endsAt) : NaN;
    if (!Number.isNaN(ends) && ends <= now.getTime()) continue;
    const title = event.title.toLowerCase();
    const shared = words.filter((word) => title.includes(word)).length;
    if (!shared) continue;
    if (!Number.isNaN(start) && !Number.isNaN(begins)) {
      const until = Number.isNaN(ends) ? begins : ends;
      if (!(begins < start + SIMILAR_WINDOW_MS && until > start - SIMILAR_WINDOW_MS)) continue;
    }
    let distance = 0;
    if (point) {
      if (event.body?.online) continue;
      if (event.latitude !== undefined && event.longitude !== undefined) {
        distance = metres(point, { latitude: event.latitude, longitude: event.longitude });
        if (distance > SIMILAR_RADIUS_M) continue;
      }
    }
    ranked.push({ event, shared, apart: Number.isNaN(start) ? 0 : Number.isNaN(begins) ? Infinity : Math.abs(begins - start), distance });
  }
  // Sample events without a start come after dated ones.
  ranked.sort((a, b) => b.shared - a.shared || (a.apart === b.apart ? 0 : a.apart < b.apart ? -1 : 1) || a.distance - b.distance);
  return ranked.slice(0, SIMILAR_MAX).map(({ event }) => event);
}

/** The answer in time, or nothing: a slow or failed search never holds up publishing. */
export async function similarInTime(search: () => Promise<EventItem[]>, waitMs = SIMILAR_WAIT_MS): Promise<EventItem[]> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<EventItem[]>((done) => { timer = setTimeout(() => done([]), waitMs); });
  try {
    return await Promise.race([search(), late]);
  } catch {
    return [];
  } finally {
    clearTimeout(timer);
  }
}

/** Existing events appear while the person looks at the button: bring them into view and read them out. */
export function showSimilar(section: HTMLElement | null) {
  section?.focus();
  section?.scrollIntoView({ block: "nearest" });
}
