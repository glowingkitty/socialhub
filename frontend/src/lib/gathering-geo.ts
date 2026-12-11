/** Map positions for events and spaces (fixture coordinates in Berlin), and the events and spaces
 * the shared place picker suggests while they are relevant. */
import { t } from "./i18n";
import { spaces as fixtureSpaces, events as fixtureEvents } from "./fixtures";
import type { EventItem, GeoPoint, MeetingPlace, SpaceItem } from "./types";

// Older saved demo data has only the illustrative x/y (0–100 %) positions: map them onto
// the Friedrichshain/Kreuzberg area the illustrative map showed.
const AREA = { north: 52.528, south: 52.478, west: 13.39, east: 13.48 };

export function gatheringPoint(item: EventItem | SpaceItem): GeoPoint {
  if (typeof item.latitude === "number" && typeof item.longitude === "number") return { latitude: item.latitude, longitude: item.longitude };
  const fixture = [...fixtureSpaces, ...fixtureEvents].find((entry) => entry.id === item.id) ?? ("spaceId" in item ? fixtureSpaces.find((space) => space.id === item.spaceId) : undefined);
  if (fixture?.latitude !== undefined && fixture.longitude !== undefined) return { latitude: fixture.latitude, longitude: fixture.longitude };
  return {
    latitude: AREA.north - ((AREA.north - AREA.south) * item.y) / 100,
    longitude: AREA.west + ((AREA.east - AREA.west) * item.x) / 100,
  };
}

/** Great-circle distance in metres. */
export function metres(a: GeoPoint, b: GeoPoint) {
  const rad = Math.PI / 180;
  const dLat = (b.latitude - a.latitude) * rad;
  const dLon = (b.longitude - a.longitude) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.latitude * rad) * Math.cos(b.latitude * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.min(1, Math.sqrt(h)));
}

// ---- events and spaces the shared place picker suggests ---------------------------------------
// Apple counterpart: SocialHubKit PrivateProfile (gatheringPlaces, gatheringLabel, nearestGathering).

/** An event with its times (RFC 3339) or a space with its kind (e.g. "Hackerspace"). */
export type GatheringTiming = { type: "event"; startsAt?: string; endsAt?: string } | { type: "space"; kind?: string };
/** A place the picker may suggest: the meeting place plus what kind of gathering it is. */
export interface GatheringPlace { place: MeetingPlace; gathering: GatheringTiming }

/** Events are suggested from this long before they start until this long after they end. */
export const EVENT_RELEVANCE_MARGIN_MS = 2 * 60 * 60 * 1000;
/** An event without an end time is assumed to last 3 hours (a typical meetup or evening). */
export const ASSUMED_EVENT_DURATION_MS = 3 * 60 * 60 * 1000;
/** Events and spaces within this distance are preferred over map places. */
export const GATHERING_RADIUS_M = 300;

const MINUTE = 60 * 1000;
/** "40 min" under an hour, else whole hours ("1 h", "2 h"). */
const span = (ms: number) => (ms < 60 * MINUTE ? t("places.spanMinutes", { count: Math.max(1, Math.round(ms / MINUTE)) }) : t("places.spanHours", { count: Math.round(ms / (60 * MINUTE)) }));

/**
 * The picker's label for an event or space at `now` ("Event · now", "Event · starts in 40 min",
 * "Event · ended 1 h ago", "Space · hackerspace"), or null while an event is not relevant: more
 * than 2 h before its start or after its end, or without a readable start time. Times are RFC 3339
 * instants with their offset, so they compare correctly in any time zone (a time without an
 * offset is read in this device's time zone). Spaces are never time-limited.
 */
export function gatheringLabel(gathering: GatheringTiming, now: Date): string | null {
  if (gathering.type === "space") {
    const kind = gathering.kind?.trim().toLocaleLowerCase();
    return kind ? t("places.gatheringSpaceKind", { kind }) : t("places.gatheringSpace");
  }
  const start = gathering.startsAt ? Date.parse(gathering.startsAt) : NaN;
  if (Number.isNaN(start)) return null;
  const givenEnd = gathering.endsAt ? Date.parse(gathering.endsAt) : NaN;
  const end = Number.isNaN(givenEnd) || givenEnd < start ? start + ASSUMED_EVENT_DURATION_MS : givenEnd;
  const at = now.getTime();
  if (at < start - EVENT_RELEVANCE_MARGIN_MS || at > end + EVENT_RELEVANCE_MARGIN_MS) return null;
  if (at < start) return t("places.gatheringStartsIn", { span: span(start - at) });
  if (at < end) return t("places.gatheringNow");
  return at - end < MINUTE ? t("places.gatheringJustEnded") : t("places.gatheringEndedAgo", { span: span(at - end) });
}

/** The closest event or space within 300 m of `here` that is relevant at `now`, with its label. */
export function nearestGathering(here: GeoPoint, gatherings: GatheringPlace[], now: Date): { place: MeetingPlace; label: string; distance: number } | null {
  let best: { place: MeetingPlace; label: string; distance: number } | null = null;
  for (const { place, gathering } of gatherings) {
    if (typeof place.latitude !== "number" || typeof place.longitude !== "number") continue;
    const distance = metres(here, { latitude: place.latitude, longitude: place.longitude });
    if (distance > GATHERING_RADIUS_M || (best && distance >= best.distance)) continue;
    const label = gatheringLabel(gathering, now);
    if (label) best = { place, label, distance };
  }
  return best;
}

/** Two entries closer than this with the same name are one place. */
export const SAME_PLACE_M = 30;

/** The same place: the same name (ignoring case) within 30 m. */
export function samePlace(a: MeetingPlace, b: MeetingPlace): boolean {
  if (typeof a.latitude !== "number" || typeof a.longitude !== "number" || typeof b.latitude !== "number" || typeof b.longitude !== "number") return false;
  return a.name.trim().toLocaleLowerCase() === b.name.trim().toLocaleLowerCase()
    && metres({ latitude: a.latitude, longitude: a.longitude }, { latitude: b.latitude, longitude: b.longitude }) < SAME_PLACE_M;
}

/**
 * A space (or event) is often also on the map under its own name (xHain the space and xHain the
 * hackerspace): the picker lists it once, as the space or event, filled in with the map venue's
 * address, city and country, and drops the map duplicate. An event at a venue keeps the venue.
 */
export function mergeGatheringVenue<T extends MeetingPlace>(gathering: T | undefined, found: T[]): { gathering?: T; found: T[] } {
  const venue = gathering ? found.find((place) => samePlace(place, gathering)) : undefined;
  if (!gathering || !venue) return { gathering, found };
  return {
    gathering: { ...gathering, address: gathering.address ?? venue.address, city: gathering.city ?? venue.city, country: gathering.country ?? venue.country },
    found: found.filter((place) => place !== venue),
  };
}

/** Events and spaces as places to pick: the shared place picker prefers one within 300 m. */
export function gatheringPlaces(items: (EventItem | SpaceItem)[]): GatheringPlace[] {
  return items.map((item) => {
    const point = gatheringPoint(item);
    const place: MeetingPlace = { name: item.title, address: item.address, latitude: point.latitude, longitude: point.longitude, source: "nearby" };
    const gathering: GatheringTiming = "spaceId" in item
      ? { type: "event", startsAt: item.startsAt, endsAt: item.endsAt }
      : { type: "space", kind: item.category || undefined };
    return { place, gathering };
  });
}
