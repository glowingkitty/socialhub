/** Map positions for events and spaces (fixture coordinates in Berlin). */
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

/** Events and spaces as places to pick: the shared place picker prefers one within 300 m. */
export function gatheringPlaces(items: (EventItem | SpaceItem)[]): MeetingPlace[] {
  return items.map((item) => {
    const point = gatheringPoint(item);
    return { name: item.title, address: item.address, latitude: point.latitude, longitude: point.longitude, source: "nearby" as const };
  });
}
