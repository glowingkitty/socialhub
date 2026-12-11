import type { CommunityPlace, SpaceItem } from "./types";

/** Legacy space addresses are a community's first meeting place. Preserve community IDs and saves. */
export function communityPlaces(community: SpaceItem): CommunityPlace[] {
  if (community.meetingPlaces) return community.meetingPlaces;
  const address = community.address.trim();
  if (!address) return [];
  return [{
    id: address.toLocaleLowerCase().replace(/\s+/g, " "),
    address,
    city: community.city,
    latitude: community.latitude,
    longitude: community.longitude,
  }];
}
