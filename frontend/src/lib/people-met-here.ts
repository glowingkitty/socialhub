/**
 * "People met here" on a space (owner request, 20 Dec 2026): everyone you met at this space,
 * worked out on this device from your own meeting records, the same source and matching the
 * profile's "We met here" card and "Met at <space>" link use (`metTarget`, lib/met-default.ts).
 * Only you see it and nothing about it is sent anywhere. Apple: `PeopleMetHere` in SocialHubKit.
 */
import { relationOf } from "./circle-order";
import { linkMeetingPlace } from "./met-default";
import { isProfileLink, linkedProfileId, privateRecordFor } from "./private-messengers";
import type { EventItem, MeetingPlace, Person, SavedContact, SpaceItem } from "./types";

export interface MetHereEntry {
  /** The SocialHub person (opens their profile) or the saved contact. */
  kind: "person" | "contact";
  id: string;
  name: string;
  /** The meeting date as saved (any precision), when there is one. */
  date?: string;
}

/** Whether a meeting place is this space: linked to it, the same place by name and spot, or an event held there. */
export function metAtSpace(place: MeetingPlace | null | undefined, space: Pick<SpaceItem, "id">, spaces: SpaceItem[], events: EventItem[]): boolean {
  if (!place) return false;
  if (place.eventId) {
    const event = events.find((candidate) => candidate.id === place.eventId);
    if (event?.spaceId === space.id) return true;
  }
  return linkMeetingPlace(place, spaces).spaceId === space.id;
}

const time = (date?: string) => {
  const value = date ? Date.parse(date.length === 4 ? `${date}-01-01` : date.length === 7 ? `${date}-01` : date) : NaN;
  return Number.isNaN(value) ? 0 : value;
};

/** People you met at `space`, newest meeting first. Nobody who is not a connection or a saved contact. */
export function peopleMetHere(input: {
  space: Pick<SpaceItem, "id">; spaces: SpaceItem[]; events: EventItem[]; people: Person[]; contacts: SavedContact[];
}): MetHereEntry[] {
  const { space, spaces, events, people, contacts } = input;
  const found: MetHereEntry[] = [];
  for (const person of people) {
    if (person.id === "me" || relationOf(person) === "other") continue;
    // Your private record of them wins over the profile's own meeting place (as in Chats).
    const place = privateRecordFor(person.id, contacts)?.meetingPlace ?? person.meetingPlace;
    if (metAtSpace(place, space, spaces, events)) found.push({ kind: "person", id: person.id, name: person.privateName || person.name, date: place?.date });
  }
  for (const contact of contacts) {
    if (contact.notMet || isProfileLink(contact, people) || linkedProfileId(contact)) continue;
    if (metAtSpace(contact.meetingPlace, space, spaces, events))
      found.push({ kind: "contact", id: contact.id, name: contact.name.trim() || contact.phone.trim(), date: contact.meetingPlace?.date });
  }
  return found.sort((a, b) => time(b.date) - time(a.date) || a.name.localeCompare(b.name));
}
