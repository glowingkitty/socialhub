/**
 * Where you met someone, for the person page of the refined design: your own note wins over what
 * the other person shared when you connected. A change is saved in your private, end-to-end
 * encrypted record for them (the one that already keeps your ways to reach them); nothing is sent
 * to the other person.
 */
import { backend } from "./backend";
import { REAL_BACKEND } from "./backend/mode";
import { demo, draftFromContact, emptyDraft } from "./demo";
import { eventPlace, spacePlace } from "./met-default";
import type { PlaceChoice } from "./place-choices";
import { privateRecordFor, profileLinkAccount } from "./private-messengers";
import type { MeetingPlace, Person, SavedContact } from "./types";

export function metPlaceOf(person: Person): MeetingPlace | undefined {
  return privateRecordFor(person.id, demo.contacts)?.meetingPlace ?? person.meetingPlace;
}

export async function saveMetPlace(target: { person: Person } | { contact: SavedContact }, meetingPlace: MeetingPlace): Promise<void> {
  const record = "contact" in target ? target.contact : privateRecordFor(target.person.id, demo.contacts);
  const draft = record ? draftFromContact(record)
    : "person" in target ? { ...emptyDraft(), name: target.person.name, accounts: [profileLinkAccount(target.person.id)] } : emptyDraft();
  await backend().contacts.save({ ...draft, meetingPlace }, record?.id);
}

/** What the place picker hands back, as the place where you met. */
export function placeFromChoice(choice: PlaceChoice): MeetingPlace {
  if (choice.kind === "event") {
    const event = demo.events.find(({ id }) => id === choice.mention.id);
    return event ? eventPlace(event, demo.spaces) : { source: "nearby", ...choice.place, name: choice.mention.name, eventId: choice.mention.id };
  }
  if (choice.kind === "space") {
    const space = demo.spaces.find(({ id }) => id === choice.mention.id);
    return space ? spacePlace(space) : { source: "nearby", ...choice.place, name: choice.mention.name, spaceId: choice.mention.id };
  }
  return choice.place;
}

// A space noted before it was linked is the same place as the linked one: then the name decides.
const same = (a: MeetingPlace, b: MeetingPlace) => a.eventId && b.eventId ? a.eventId === b.eventId
  : !a.eventId && !b.eventId && a.spaceId && b.spaceId ? a.spaceId === b.spaceId : a.name.trim() === b.name.trim();

/** Up to `limit` places offered as tiles: the chosen one, then where you met others most recently.
 * The live build keeps the sample people in the store (`real`): nobody met them anywhere. */
export function metSuggestions(current: MeetingPlace | null | undefined, limit = 3, real = REAL_BACKEND): MeetingPlace[] {
  const others = [...demo.contacts.map(({ meetingPlace }) => meetingPlace), ...demo.people.filter(({ id, connected }) => connected && (!real || id.startsWith("acct:"))).map(({ meetingPlace }) => meetingPlace)]
    .filter((place): place is MeetingPlace => !!place?.name.trim() && place.name.trim().toLowerCase() !== "online")
    .sort((a, b) => (b.date ?? "").localeCompare(a.date ?? ""));
  const out: MeetingPlace[] = current ? [current] : [];
  for (const { date: _date, ...place } of others) if (out.length < limit && !out.some((known) => same(known, place))) out.push(place);
  return out;
}
export const samePlaceAs = same;
