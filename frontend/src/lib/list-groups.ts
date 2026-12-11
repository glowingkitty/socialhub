/**
 * Shared list grouping for People, Posts, Events and Spaces (one logic for all four):
 * - "Nearby first" (the default sort): grouped by place, nearest first. The current city,
 *   then the next nearby city that has items, then further out (Berlin → Potsdam → Leipzig).
 * - "Newest" (posts): Today, This week, Earlier.
 * - "Upcoming" (events): Today, This week, This weekend, Next week, Later.
 * - Any other sort (e.g. A–Z): one flat list without headings.
 * Pure functions over browser-local fixtures; no lookups.
 */
import { KNOWN_CITIES, knownCity } from "./places";
import type { GeoPoint } from "./types";

export type ListSection = "people" | "posts" | "events" | "spaces";
export type ListSort = "nearby" | "newest" | "upcoming" | "name";

/** Sort options per section; the first is the default. */
export const SORTS: Record<ListSection, { id: ListSort; label: string }[]> = {
  people: [
    { id: "nearby", label: "Nearby first" },
    { id: "name", label: "Name (A–Z)" },
  ],
  posts: [
    { id: "nearby", label: "Nearby first" },
    { id: "newest", label: "Newest" },
  ],
  events: [
    { id: "nearby", label: "Nearby first" },
    { id: "upcoming", label: "Upcoming" },
    { id: "name", label: "Name (A–Z)" },
  ],
  spaces: [
    { id: "nearby", label: "Nearby first" },
    { id: "name", label: "Name (A–Z)" },
  ],
};
export const DEFAULT_SORT: ListSort = "nearby";
export function sortsFor(section: ListSection) {
  return SORTS[section];
}
export function validSort(section: ListSection, sort: string | undefined): ListSort {
  return SORTS[section].some((option) => option.id === sort) ? (sort as ListSort) : DEFAULT_SORT;
}

/** Two-line heading: small kicker above, the large name below. */
export interface ListHeading {
  kicker?: string;
  title: string;
}
export interface ListGroup<T> {
  key: string;
  heading: ListHeading | null;
  /** Place groups: the city and its distance from the current city. */
  city?: string;
  distanceKm?: number;
  items: T[];
}

const NOUN: Record<ListSection, string> = { people: "People", posts: "Posts", events: "Events", spaces: "Communities" };

export function distanceKm(a: GeoPoint, b: GeoPoint) {
  const radians = Math.PI / 180;
  const dLat = (b.latitude - a.latitude) * radians;
  const dLon = (b.longitude - a.longitude) * radians;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.latitude * radians) * Math.cos(b.latitude * radians) * Math.sin(dLon / 2) ** 2;
  return 2 * 6371 * Math.asin(Math.sqrt(h));
}

const title = (key: string) => key.replace(/(^|[\s-])\p{L}/gu, (char) => char.toLocaleUpperCase("en"));
/** The fixture city a point belongs to (nearest known city within `maxKm`). */
export function cityNear(point: GeoPoint | undefined, maxKm = 30): string | undefined {
  if (!point) return undefined;
  let best: [string, number] | undefined;
  for (const [key, centre] of Object.entries(KNOWN_CITIES)) {
    const km = distanceKm(point, centre);
    if (km <= maxKm && (!best || km < best[1])) best = [key, km];
  }
  return best ? title(best[0]) : undefined;
}

const normalize = (value: string | undefined) => value?.split(",")[0].trim().toLocaleLowerCase("en") ?? "";

/** Where an item is: a city name and/or a point (the city is derived from the point). */
export interface Placed {
  city?: string;
  point?: GeoPoint;
}

/**
 * Group by city, nearest first: the current city, then the other cities by distance from
 * it (cities without a known position after those, A–Z). Items without a place go into
 * trailing groups named by `unplaced` (e.g. "Around the world"), in its order.
 */
/**
 * People and Posts split every city by relationship, in this order: your own posts,
 * close friends, then people you've met ("Close friends nearby" · Berlin, "People you've
 * met nearby" · Berlin, then the next city outward).
 */
export type Tier = "you" | "close" | "met";
const TIERS: Tier[] = ["you", "close", "met"];
const TIER_KICKER: Record<"people" | "posts", Record<Tier, [string, string]>> = {
  people: { you: ["You", "You"], close: ["Close friends nearby", "Close friends around"], met: ["People you've met nearby", "People you've met around"] },
  posts: { you: ["Your posts", "Your posts"], close: ["Posts from close friends nearby", "Posts from close friends around"], met: ["Posts from people you've met nearby", "Posts from people you've met around"] },
};

export function groupByPlace<T>(
  section: ListSection,
  items: T[],
  placeOf: (item: T) => Placed | null,
  here: string,
  unplaced: (item: T) => string = () => "Around the world",
  tierOf?: (item: T) => Tier,
): ListGroup<T>[] {
  const origin = knownCity(here);
  const cities = new Map<string, ListGroup<T>>();
  const rest = new Map<string, ListGroup<T>>();
  for (const item of items) {
    const place = placeOf(item);
    const city = place?.city?.split(",")[0].trim() || cityNear(place?.point);
    if (!city) {
      const label = unplaced(item);
      const group = rest.get(label) ?? { key: `other:${label}`, heading: { title: label }, items: [] };
      group.items.push(item);
      rest.set(label, group);
      continue;
    }
    const key = normalize(city);
    let group = cities.get(key);
    if (!group) {
      const centre = knownCity(city) ?? place?.point;
      const local = key === normalize(here);
      group = {
        key: `city:${key}`,
        heading: null,
        city,
        distanceKm: local ? 0 : origin && centre ? Math.round(distanceKm(origin, centre)) : undefined,
        items: [],
      };
      cities.set(key, group);
    }
    group.items.push(item);
  }
  const sorted = [...cities.values()].sort(
    (a, b) => (a.distanceKm ?? Infinity) - (b.distanceKm ?? Infinity) || a.city!.localeCompare(b.city!),
  );
  if (!tierOf || (section !== "people" && section !== "posts")) {
    for (const group of sorted)
      group.heading = { kicker: `${NOUN[section]} ${group.distanceKm === 0 ? "nearby" : "around"}`, title: group.city! };
    return [...sorted, ...rest.values()];
  }
  // Each city splits by relationship (empty tiers are left out).
  const split: ListGroup<T>[] = [];
  for (const group of sorted)
    for (const tier of TIERS) {
      const items = group.items.filter((item) => tierOf(item) === tier);
      if (!items.length) continue;
      const [nearby, around] = TIER_KICKER[section][tier];
      split.push({
        ...group,
        key: `${group.key}:${tier}`,
        heading: { kicker: group.distanceKm === 0 ? nearby : around, title: group.city! },
        items,
      });
    }
  return [...split, ...rest.values()];
}

const DAY = 24 * 60 * 60 * 1000;
const startOfDay = (date: Date) => new Date(date.getFullYear(), date.getMonth(), date.getDate());
/** Monday-based weekday: 0 = Monday … 6 = Sunday. */
const weekday = (date: Date) => (date.getDay() + 6) % 7;

/** Posts, newest first: Today, This week (the last seven days), Earlier. */
export function groupByNewest<T>(items: T[], dateOf: (item: T) => Date | null, now: Date): ListGroup<T>[] {
  const today = startOfDay(now).getTime();
  const buckets: [string, (time: number) => boolean][] = [
    ["Today", (time) => time >= today],
    ["This week", (time) => time >= today - 6 * DAY],
    ["Earlier", () => true],
  ];
  const dated = items
    .map((item, index) => ({ item, index, time: dateOf(item)?.getTime() ?? -Infinity }))
    .sort((a, b) => b.time - a.time || a.index - b.index);
  return bucketed(dated, buckets);
}

/**
 * Events, soonest first: Today, This week (the weekdays left before the weekend),
 * This weekend, Next week, Later. Past events are left out by the caller.
 */
export function groupByUpcoming<T>(items: T[], dateOf: (item: T) => Date | null, now: Date): ListGroup<T>[] {
  const today = startOfDay(now).getTime();
  const day = weekday(now);
  const saturday = today + (5 - Math.min(day, 5)) * DAY;
  const nextMonday = today + (7 - day) * DAY;
  const buckets: [string, (time: number) => boolean][] = [
    ["Today", (time) => time < today + DAY],
    ["This week", (time) => time < saturday],
    ["This weekend", (time) => time < nextMonday],
    ["Next week", (time) => time < nextMonday + 7 * DAY],
    ["Later", () => true],
  ];
  const dated = items
    .map((item, index) => ({ item, index, time: dateOf(item)?.getTime() ?? Infinity }))
    .sort((a, b) => a.time - b.time || a.index - b.index);
  return bucketed(dated, buckets);
}

function bucketed<T>(dated: { item: T; time: number }[], buckets: [string, (time: number) => boolean][]) {
  const groups: ListGroup<T>[] = [];
  for (const { item, time } of dated) {
    const label = buckets.find(([, inside]) => inside(time))![0];
    let group = groups.find((entry) => entry.key === `time:${label}`);
    if (!group) groups.push((group = { key: `time:${label}`, heading: { title: label }, items: [] }));
    group.items.push(item);
  }
  // Keep the bucket order even when an earlier bucket fills later.
  const order = buckets.map(([label]) => `time:${label}`);
  return groups.sort((a, b) => order.indexOf(a.key) - order.indexOf(b.key));
}

/** Any other sort: one flat list, no headings. */
export function flatList<T>(items: T[], compare?: (a: T, b: T) => number): ListGroup<T>[] {
  const sorted = compare ? [...items].sort(compare) : items;
  return sorted.length ? [{ key: "all", heading: null, items: sorted }] : [];
}

/**
 * The demo's "today" (the fixtures' dates are written relative to it: the crafting night
 * is tonight, the garden afternoon this weekend).
 */
export const DEMO_TODAY = new Date(2026, 9, 23, 12, 0);

const MONTHS = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];
/** "Fri, Oct 23" (+ "18:00–21:00") → a Date in the demo year. */
export function eventDate(date: string, time = "", now = DEMO_TODAY): Date | null {
  const match = /([A-Za-z]{3})[a-z]*\.?\s+(\d{1,2})/.exec(date.split(",").slice(-1)[0] ?? date);
  if (!match) return null;
  const month = MONTHS.indexOf(match[1].toLocaleLowerCase("en"));
  if (month < 0) return null;
  const [hours, minutes] = (/(\d{1,2}):(\d{2})/.exec(time) ?? [, "0", "0"]).slice(1).map(Number);
  return new Date(now.getFullYear(), month, Number(match[2]), hours, minutes);
}

const WEEKDAYS = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"];
/** "2 min ago", "3 hours ago", "Yesterday, 11:40", "Monday", "Oct 12" → a Date before `now`. */
export function postDate(time: string, now = DEMO_TODAY): Date | null {
  const text = time.trim().toLocaleLowerCase("en");
  const ago = /^(\d+)\s*(min|minute|hour|day|week)s?\s+ago$/.exec(text);
  if (ago) {
    const unit = { min: 60e3, minute: 60e3, hour: 3600e3, day: DAY, week: 7 * DAY }[ago[2] as "min"];
    return new Date(now.getTime() - Number(ago[1]) * unit);
  }
  const [first, clock] = text.split(",").map((part) => part.trim());
  const [hours, minutes] = (/(\d{1,2}):(\d{2})/.exec(clock ?? first) ?? [, "12", "0"]).slice(1).map(Number);
  const at = (base: number) => {
    const date = new Date(base);
    date.setHours(hours, minutes, 0, 0);
    return date;
  };
  const today = startOfDay(now).getTime();
  if (first === "just now") return now;
  if (/^\d{1,2}:\d{2}$/.test(first)) return at(today);
  if (first === "today") return at(today);
  if (first === "yesterday") return at(today - DAY);
  const day = WEEKDAYS.indexOf(first);
  if (day >= 0) return at(today - (((weekday(now) - day + 7) % 7) || 7) * DAY);
  const date = eventDate(first, clock, now);
  return date && date > now ? new Date(date.getFullYear() - 1, date.getMonth(), date.getDate()) : date;
}
