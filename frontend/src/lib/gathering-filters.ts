/** The filters of Events and Spaces in the refined design. Everything is worked out on this device from the loaded lists. */
import { nextOpening, parseOpeningHours } from "./opening-hours";
import type { GeoPoint } from "./types";

export type EventWhen = "" | "week" | "today" | "tomorrow" | "weekend";
export interface EventNarrowing { when: EventWhen; /** km; 0 is any. */ distance: number; friends: boolean }
export interface SpaceNarrowing { types: string[]; distance: number; open: boolean; friends: boolean }
export const noEventNarrowing: EventNarrowing = { when: "", distance: 0, friends: false };
export const noSpaceNarrowing: SpaceNarrowing = { types: [], distance: 0, open: false, friends: false };
export const eventNarrowingCount = (value: EventNarrowing) => Number(!!value.when) + Number(!!value.distance) + Number(value.friends);
export const spaceNarrowingCount = (value: SpaceNarrowing) => value.types.length + Number(!!value.distance) + Number(value.open) + Number(value.friends);

/** The slider's stops in km; the far end means any distance (stored as 0). */
export const DISTANCES = [1, 2, 5, 10, 25, 50, 100, 0];

const dayStart = (date: Date, add = 0) => new Date(date.getFullYear(), date.getMonth(), date.getDate() + add).getTime();

/** Does the event take place in this span? One under way counts for the days it covers. */
export function matchesWhen(when: EventWhen, start: number, end: number | undefined, now: Date): boolean {
  if (!when) return true;
  if (!Number.isFinite(start)) return false;
  const weekday = (now.getDay() + 6) % 7;
  const [from, to] = when === "today" ? [dayStart(now), dayStart(now, 1)]
    : when === "tomorrow" ? [dayStart(now, 1), dayStart(now, 2)]
    // Saturday and Sunday; on a Sunday only what is left of it.
    : when === "weekend" ? [dayStart(now, Math.max(0, 5 - weekday)), dayStart(now, 7 - weekday)]
    : [dayStart(now), dayStart(now, 7 - weekday)];
  return start < to && Math.max(end ?? start, start) >= from;
}

/** Within the distance of the reader's city; something without a known place doesn't match. */
export function withinDistance(distance: number, here: GeoPoint | undefined, there: GeoPoint | undefined, km: (a: GeoPoint, b: GeoPoint) => number): boolean {
  if (!distance) return true;
  return !!here && !!there && km(here, there) <= distance;
}

/** Open right now, when the hours can be read as days. */
export function isOpenNow(hours: string, now: Date): boolean {
  const week = parseOpeningHours(hours);
  return !!week && !!nextOpening(week, now)?.open;
}
