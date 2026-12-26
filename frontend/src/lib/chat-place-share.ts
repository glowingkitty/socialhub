import { chatPlace, placeText, type ChatPlace } from "./chat-place";
import { congressEvents } from "./conference-schedule";
import { demo } from "./demo";
import { gatheringLink } from "./post-gatherings";
import { gatheringShared, gatheringSnapshot } from "./shared-items";
import type { MeetingPlace, SharedItem } from "./types";

/** What sharing a place sends, all of it inside the encrypted message. */
export interface PlaceMessage { text: string; place?: ChatPlace; shared?: SharedItem }

/**
 * An event or space that is on SocialHub goes as its card, like from its own page (docs/specs/
 * chat-shared-items.md); any other place with its name, address and spot. Of an event that isn't
 * public only the venue is told.
 */
export function placeMessage(place: MeetingPlace): PlaceMessage {
  if (place.eventId) {
    const event = [...demo.events, ...congressEvents].find(({ id }) => id === place.eventId);
    if (event && event.audience && event.audience !== "public") {
      const venue = chatPlace({ ...place, name: event.venue || place.address || event.title });
      return { text: placeText(venue), place: venue };
    }
  }
  const [kind, id] = place.eventId ? ["event" as const, place.eventId] : ["space" as const, place.spaceId];
  if (id) {
    const known = gatheringShared(kind, id);
    return { text: gatheringLink(kind, id), shared: "name" in known && known.name ? known : gatheringSnapshot(kind, id, place.name) };
  }
  const plain = chatPlace(place);
  return { text: placeText(plain), place: plain };
}
