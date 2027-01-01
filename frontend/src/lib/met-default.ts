/**
 * "Where did you meet?" (docs/specs/met-default.md): the default place, the picker's ranking and
 * the links from a met place to the SocialHub event or space it is. Pure functions: the position
 * is read and compared on the device by the caller and never leaves it. Apple: SocialHubKit
 * `MetDefault.swift`.
 *
 * Default, in this order (the person can change it before saving). A place someone chose on the code
 * screen comes before all of it (`OwnPick`, met-context.ts):
 *  1. checked in at an event or space now → that event or space;
 *  2. a joined or Interested event that is on now → that event (its venue space as well);
 *  3. an event or space named in the connection code that was scanned (the other person's own
 *     check-in or joined event; a public id, so someone without an account lands connected);
 *  4. a saved space the position is near → that space;
 *  5. nothing here: the picker keeps its own behaviour (plain location, map place).
 */
import { checkinTarget, nearSavedSpace, offeredEvents, type EventCheckin, type SpaceCheckin } from "./checkins";
import { gatheringLabel, gatheringPoint, metres, samePlace } from "./gathering-geo";
import type { EventItem, GeoPoint, MeetingPlace, SpaceItem } from "./types";

export type MetReason = "picked" | "checkin" | "joined" | "code" | "near";
export interface MetDefault { place: MeetingPlace; reason: MetReason }

/** An event or space named in a connection code: only its public id. */
export interface MetHint { kind: "event" | "space"; id: string }

export interface MetDefaultInput {
  now: number;
  /** Events with `startsAt` (sample events: `timedEvents`). */
  events: EventItem[];
  spaces: SpaceItem[];
  own: { event: EventCheckin | null; space: SpaceCheckin | null };
  /** The device position when location is already allowed; never asked for here. */
  position?: GeoPoint | null;
  hint?: MetHint | null;
}

const clean = <T extends object>(value: T): T =>
  Object.fromEntries(Object.entries(value).filter(([, v]) => v !== undefined && v !== "")) as T;

/** An event as the place where people met: the event's name, linked to it and its venue space. */
export function eventPlace(event: EventItem, spaces: SpaceItem[]): MeetingPlace {
  const venue = spaces.find((space) => space.id === event.spaceId);
  return clean<MeetingPlace>({
    name: event.title, eventId: event.id, spaceId: venue?.id ?? event.spaceId, address: event.address || venue?.address,
    city: venue?.city, ...gatheringPoint(event), source: "nearby",
  });
}

/** A space as the place where people met. */
export function spacePlace(space: SpaceItem): MeetingPlace {
  return clean<MeetingPlace>({ name: space.title, spaceId: space.id, address: space.address, city: space.city, ...gatheringPoint(space), source: "nearby" });
}

/** The default place for a new contact, or null (the picker then behaves as before). */
export function defaultMetPlace(input: MetDefaultInput): MetDefault | null {
  const { now, events, spaces, own, hint } = input;
  // 1. Checked in now (an event check-in belongs to the conference, not a talk).
  if (own.event && new Date(own.event.endsAt).getTime() > now) {
    const event = events.find((candidate) => candidate.id === own.event!.eventId);
    if (event) return { place: eventPlace(checkinTarget(event, events), spaces), reason: "checkin" };
  }
  if (own.space && own.space.until > now) {
    const space = spaces.find((candidate) => candidate.id === own.space!.spaceId);
    if (space) return { place: spacePlace(space), reason: "checkin" };
  }
  // 2. Joined or Interested, on now (the check-in window: 15 minutes before the start to the end).
  const joined = offeredEvents(events, now)[0];
  if (joined) return { place: eventPlace(joined, spaces), reason: "joined" };
  // 3. Named by the scanned code.
  if (hint) {
    if (hint.kind === "event") {
      const event = events.find((candidate) => candidate.id === hint.id);
      if (event) return { place: eventPlace(checkinTarget(event, events), spaces), reason: "code" };
    } else {
      const space = spaces.find((candidate) => candidate.id === hint.id);
      if (space) return { place: spacePlace(space), reason: "code" };
    }
  }
  // 4. Near a saved space.
  const near = nearSavedSpace(spaces, input.position, []);
  if (near) return { place: spacePlace(near), reason: "near" };
  return null;
}

/* ------------------------------------------------------------------ connection code hint */

const HINT_ID = /^[a-zA-Z0-9_.-]{1,128}$/;
/** `e.<id>` / `s.<id>` in the code's URL fragment (never sent to the server). */
export function encodeMetHint(hint: MetHint | null | undefined): string | null {
  if (!hint || !HINT_ID.test(hint.id)) return null;
  return `${hint.kind === "event" ? "e" : "s"}.${hint.id}`;
}
export function parseMetHint(value: string | null | undefined): MetHint | null {
  const match = /^([es])\.(.+)$/.exec(value ?? "");
  if (!match || !HINT_ID.test(match[2])) return null;
  return { kind: match[1] === "e" ? "event" : "space", id: match[2] };
}

/**
 * What a code may name for the person who shows it: where they are checked in, else the event
 * they joined that is on now. Only public events and spaces: the id is read by whoever scans.
 */
export function hintForOwnCode(input: Omit<MetDefaultInput, "position" | "hint">): MetHint | null {
  const found = defaultMetPlace({ ...input, position: null, hint: null });
  return found ? publicHint(found.place, input.events, input.spaces) : null;
}

/** The public event or space a place is, or null: anything else never goes into a code. */
export function publicHint(place: MeetingPlace, events: EventItem[], spaces: SpaceItem[]): MetHint | null {
  if (place.eventId) {
    const event = events.find((candidate) => candidate.id === place.eventId);
    return event && (!event.audience || event.audience === "public") && !event.dummy ? { kind: "event", id: event.id } : null;
  }
  const space = place.spaceId ? spaces.find((candidate) => candidate.id === place.spaceId) : undefined;
  return space && !space.dummy ? { kind: "space", id: space.id } : null;
}

/* ------------------------------------------------------------------ your own choice */

/** What you chose on the code screen: a place, or null for "no place" (`place` removed). */
export interface OwnPick {
  place: MeetingPlace | null;
  since: number;
  until: number;
  /** The check-in it was chosen with (`checkinKey`); null: not known then. */
  checkin: string | null;
}

/** Which check-in counts now; a choice ends when this changes. */
export function checkinKey(own: MetDefaultInput["own"], now: number): string {
  if (own.event && new Date(own.event.endsAt).getTime() > now) return `e.${own.event.eventId}`;
  return own.space && own.space.until > now ? `s.${own.space.spaceId}` : "";
}

/** The end of the evening: the next 4 in the morning, so a choice made before midnight lasts the night. */
export function endOfEvening(now: number): number {
  const end = new Date(now);
  end.setHours(4, 0, 0, 0);
  if (end.getTime() <= now) end.setDate(end.getDate() + 1);
  return end.getTime();
}

/** The choice while it counts. `checkin` null: the check-ins are not known (yet). */
export function activePick(pick: OwnPick | null, now: number, checkin: string | null): OwnPick | null {
  if (!pick || now < pick.since || now >= pick.until) return null;
  return pick.checkin === null || checkin === null || pick.checkin === checkin ? pick : null;
}

/** Server and device clocks may differ a little. */
const CLOCK_SLACK_MS = 60_000;
/** The chosen place for someone who connected at `at`, also when this device only hears of it later. */
export const pickedFor = (pick: OwnPick | null, at: number): MeetingPlace | null =>
  pick?.place && at >= pick.since - CLOCK_SLACK_MS && at < pick.until + CLOCK_SLACK_MS ? pick.place : null;

/* ------------------------------------------------------------------ linking */

/** The space a map place clearly is (same name within 30 m), if SocialHub lists it. */
export function matchingSpace(place: MeetingPlace, spaces: SpaceItem[]): SpaceItem | undefined {
  return spaces.find((space) => !space.dummy && samePlace(place, spacePlace(space)));
}

/**
 * The place with its SocialHub link: kept when it has one, else linked to the space it clearly is
 * (the same place by name and coordinates). Anything else stays as it is.
 */
export function linkMeetingPlace(place: MeetingPlace, spaces: SpaceItem[]): MeetingPlace {
  if (place.spaceId || place.eventId) return place;
  const space = matchingSpace(place, spaces);
  return space ? { ...place, spaceId: space.id } : place;
}

/** Where "Met at X" leads: the event, else the space, if this device lists it. */
export function metTarget(place: MeetingPlace | null | undefined, events: EventItem[], spaces: SpaceItem[]): { kind: "event" | "space"; id: string } | null {
  if (!place) return null;
  if (place.eventId && events.some((event) => event.id === place.eventId)) return { kind: "event", id: place.eventId };
  const linked = linkMeetingPlace(place, spaces);
  if (linked.spaceId && spaces.some((space) => space.id === linked.spaceId)) return { kind: "space", id: linked.spaceId };
  return null;
}

/* ------------------------------------------------------------------ picker ranking */

/** SocialHub entries are listed up to this far away without a search. */
export const NEARBY_ENTRY_M = 2_000;
export const MAX_ENTRIES = 6;

export interface MetEntry {
  place: MeetingPlace;
  kind: "event" | "space";
  /** "Event · now", "Space · hackerspace"; null for an event that is not around now (search only). */
  label: string | null;
  distance: number | null;
  /** 0 event on now · 1 space · 2 event about to start or just over · 3 other events (search only). */
  tier: number;
}

const fold = (text: string) => text.normalize("NFD").replace(/[̀-ͯ]/g, "").toLocaleLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim();

function isOn(event: EventItem, now: Date): boolean {
  const start = event.startsAt ? Date.parse(event.startsAt) : NaN;
  if (Number.isNaN(start)) return false;
  const end = event.endsAt ? Date.parse(event.endsAt) : start + 3 * 3_600_000;
  return now.getTime() >= start && now.getTime() <= end;
}

/** 0 exact name · 1 name starts with the text · 2 every word in the name · 3 words in venue/address; null: no match. */
function matchRank(query: string, place: MeetingPlace, venue: string): number | null {
  const tokens = fold(query).split(" ").filter(Boolean);
  if (!tokens.length) return 0;
  const title = fold(place.name);
  const rest = fold([place.address, place.city, venue].filter(Boolean).join(" "));
  if (!tokens.every((token) => title.includes(token) || rest.includes(token))) return null;
  const phrase = tokens.join(" ");
  return title === phrase ? 0 : title.startsWith(phrase) ? 1 : tokens.every((token) => title.includes(token)) ? 2 : 3;
}

/**
 * SocialHub's own events and spaces for the picker, best first. With a search text: those whose
 * name, venue or address contain every word (exact name, then prefix, then the rest; then events
 * that are on, spaces, other events; nearer first). Without: those near the position (events that
 * are on or about to be, and spaces). The map's results come below them (`dropMapDuplicates`).
 */
export function rankMetEntries(input: {
  query: string;
  position?: GeoPoint | null;
  now: Date;
  events: EventItem[];
  spaces: SpaceItem[];
  limit?: number;
}): MetEntry[] {
  const { query, position, now, events, spaces } = input;
  const searching = fold(query).length > 0;
  const out: { entry: MetEntry; match: number }[] = [];
  const consider = (item: EventItem | SpaceItem, kind: "event" | "space") => {
    if (item.dummy) return;
    if (kind === "event" && ((item as EventItem).cancelled || (item as EventItem).parentEventId)) return;
    const place = kind === "event" ? eventPlace(item as EventItem, spaces) : spacePlace(item as SpaceItem);
    const point = typeof place.latitude === "number" && typeof place.longitude === "number" ? { latitude: place.latitude, longitude: place.longitude } : null;
    const distance = position && point ? metres(position, point) : null;
    const label = kind === "event"
      ? gatheringLabel({ type: "event", startsAt: (item as EventItem).startsAt, endsAt: (item as EventItem).endsAt }, now)
      : gatheringLabel({ type: "space", kind: (item as SpaceItem).category || undefined }, now);
    const tier = kind === "space" ? 1 : isOn(item as EventItem, now) ? 0 : label ? 2 : 3;
    const entry: MetEntry = { place, kind, label, distance, tier };
    if (searching) {
      const match = matchRank(query, place, kind === "event" ? (item as EventItem).venue : "");
      if (match !== null) out.push({ entry, match });
    } else if (label && distance !== null && distance <= NEARBY_ENTRY_M) {
      out.push({ entry, match: 0 });
    }
  };
  for (const event of events) consider(event, "event");
  for (const space of spaces) consider(space, "space");
  out.sort((a, b) =>
    a.match - b.match || a.entry.tier - b.entry.tier ||
    (a.entry.distance ?? Infinity) - (b.entry.distance ?? Infinity) || a.entry.place.name.localeCompare(b.entry.place.name));
  return out.slice(0, input.limit ?? MAX_ENTRIES).map(({ entry }) => entry);
}

/**
 * Map places below SocialHub's: drop the one that is a listed entry (a space is often on the map
 * under its own name). An event at a venue keeps the venue as its own map place.
 */
export function dropMapDuplicates<T extends MeetingPlace>(found: T[], entries: MetEntry[]): T[] {
  return found.filter((place) => !entries.some(({ place: entry, kind }) => kind === "space" && samePlace(place, entry)));
}
