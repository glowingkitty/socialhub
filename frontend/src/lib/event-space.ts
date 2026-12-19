// An event happens at an existing space: the choices offered while creating one, and the place
// the event stores for it. Apple counterpart: apple/SocialHubKit/Sources/SocialHubKit/EventSpace.swift
import type { EventBody, SpaceItem } from "./types";
import { savedFirst } from "./joined";
import { gatheringPoint } from "./gathering-geo";
import { distanceKm } from "./list-groups";
import { knownCity } from "./places";

const norm = (value: string) => value.toLocaleLowerCase().normalize("NFKD").replace(/[^\p{L}\p{N}]/gu, "");

/** Spaces that can host an event: public, real places with an address. */
export function hostingSpaces(spaces: SpaceItem[]): SpaceItem[] {
  return spaces.filter((space) => !space.dummy && !!space.address?.trim());
}

/**
 * The picker list: matches of the search (name, address, city), saved spaces first, then nearest.
 * Without a search it shows the spaces nearby.
 */
export function spaceChoices(spaces: SpaceItem[], query: string, here?: string, limit = 6): SpaceItem[] {
  const q = norm(query);
  const found = hostingSpaces(spaces).filter((space) =>
    !q || [space.title, space.address, space.city ?? ""].some((text) => norm(text).includes(q)));
  return savedFirst(found, knownCity(here ?? ""), gatheringPoint, distanceKm).slice(0, limit);
}

/** The stored place of an event at this space: the space is the link, the rest is its address. */
export function placeAt(space: SpaceItem): NonNullable<EventBody["place"]> {
  return {
    address: space.address.trim(),
    label: space.title.trim().slice(0, 120),
    space_id: space.id,
    ...(space.latitude !== undefined && space.longitude !== undefined
      ? { lat_e6: Math.round(space.latitude * 1e6), lon_e6: Math.round(space.longitude * 1e6) } : {}),
  };
}

/** The creation rule: an in-person event names an existing space; online events need none. */
export function placeProblem(body: Pick<EventBody, "place" | "online">, known: (id: string) => boolean): "address_required" | "space_required" | null {
  if (body.online) return null;
  if (!body.place) return "address_required";
  return body.place.space_id && known(body.place.space_id) ? null : "space_required";
}
