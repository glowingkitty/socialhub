import { REAL_BACKEND } from "./backend/mode";
import { demo } from "./demo";
import { GATHERING_RADIUS_M, metres } from "./gathering-geo";
import { dropMapDuplicates, rankMetEntries } from "./met-default";
import { nearbyPlaces } from "./places";
import type { EventItem, GeoPoint, MeetingPlace, SpaceItem } from "./types";

export interface NearPlace { place: MeetingPlace; distance: number }

// Only real coordinates: a stand-in position must not claim that a space is right here.
const placed = (item: EventItem | SpaceItem) => !REAL_BACKEND || typeof item.latitude === "number" && typeof item.longitude === "number";

/**
 * Places around you as tiles (refined design): SocialHub's own spaces and the events that are on
 * within 300 m, then the map's places by distance, then SocialHub's a little farther away. Compared
 * here on the device; the map services are told a grid point only (places.ts).
 */
export async function nearPlaces(here: GeoPoint, limit = 3, signal: AbortSignal = AbortSignal.timeout(12_000)): Promise<NearPlace[]> {
  const entries = rankMetEntries({ query: "", position: here, now: new Date(),
    events: demo.events.filter((event) => placed(event) && !event.addressHidden), spaces: demo.spaces.filter(placed), limit: 12 });
  const own = entries.flatMap(({ place, distance }) => distance === null ? [] : [{ place, distance }]);
  const found = await nearbyPlaces(here.latitude, here.longitude, signal).catch(() => []);
  const others = dropMapDuplicates(found, entries).map((near) => {
    const { id: _id, kind: _kind, distance: _distance, ...place } = near;
    return { place, distance: metres(here, { latitude: near.latitude!, longitude: near.longitude! }) };
  });
  return [...own.filter(({ distance }) => distance <= GATHERING_RADIUS_M), ...others, ...own.filter(({ distance }) => distance > GATHERING_RADIUS_M)].slice(0, limit);
}

/** The one to start with: the nearest of them. */
export const nearestOf = (places: NearPlace[]) => places.reduce<NearPlace | undefined>((best, near) => !best || near.distance < best.distance ? near : best, undefined);
