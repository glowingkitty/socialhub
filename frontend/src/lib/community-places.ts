import type { CommunityPlace, SpaceItem } from "./types";

/** Legacy space addresses are a community's first meeting place. Preserve community IDs and saves. */
export function communityPlaces(community: SpaceItem): CommunityPlace[] {
  if (community.meetingPlaces) return community.meetingPlaces;
  const address = community.address.trim();
  if (!address) return [];
  return [{
    id: communityPlaceId(address, community.city),
    address,
    city: community.city,
    latitude: community.latitude,
    longitude: community.longitude,
  }];
}

export function communityPlaceId(address: string, city = "") {
  const clean = (value: string) => value.trim().replace(/\s+/g, " ").toLowerCase();
  return `${clean(city)}\n${clean(address)}`;
}
