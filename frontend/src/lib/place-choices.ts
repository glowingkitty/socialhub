/**
 * The one place picker for posts, chats, projects and events (docs/specs/place-picker.md).
 *
 * It lists what this device already holds, in sections like the "@" list: what is here now
 * (the event that is on at your position, then the space you are in), Events, Spaces, "Only the
 * city", and Other places (map search results) last. Nothing is preselected: one tap chooses.
 * Your position is used only after permission and compared here, on the device; without it,
 * events you joined that are on now come first. Apple counterpart: SocialHubKit `PlaceChoices`.
 */
import { t } from "./i18n";
import { foldSearch } from "./search-text";
import { eventMention, mentionDate, spaceMention } from "./chat-mentions";
import { mergeGatheringVenue, metres, ASSUMED_EVENT_DURATION_MS, GATHERING_RADIUS_M } from "./gathering-geo";
import type { EventItem, GeoPoint, MeetingPlace, MessageMention, SpaceItem } from "./types";

/** What the picker hands back. Events and spaces also carry their place when it is known. */
export type PlaceChoice =
  | { kind: "event"; mention: MessageMention; place?: MeetingPlace; public: boolean }
  | { kind: "space"; mention: MessageMention; place?: MeetingPlace; public: boolean }
  | { kind: "place"; place: MeetingPlace }
  | { kind: "city"; place: MeetingPlace }
  | { kind: "country"; place: MeetingPlace };
/** "text" (use the typed words as they are, "my kitchen") is opt-in: projects ask for it. */
export type PlaceChoiceKind = "event" | "space" | "place" | "city" | "map" | "text";
/** What the picker offers unless the caller says otherwise. */
export const ALL_PLACE_KINDS: readonly PlaceChoiceKind[] = ["event", "space", "place", "city", "map"];

/**
 * What a post carries from the picker (`place_ref`), the input of the core's Buffer text. The
 * link is never sent by the client: the core builds it from kind and id when `public` is true.
 */
export interface PostPlaceRef { kind: "event" | "space" | "place" | "city"; id?: string; name: string; city?: string; public: boolean }

export interface PlaceRow {
  key: string;
  choice: PlaceChoice;
  name: string;
  detail: string;
  /** Going, Interested, Saved, Been there, You're here. */
  badge?: string;
  /** An event that is on now. */
  live?: boolean;
  icon: "event" | "space" | "city" | "country" | "place";
  /** The item's picture (events and spaces), else the icon on a tile. */
  image?: string;
}

export interface PlaceSections { here: PlaceRow[]; events: PlaceRow[]; spaces: PlaceRow[]; city?: PlaceRow; country?: PlaceRow; places: PlaceRow[]; text?: PlaceRow }

/** Rows per section before anything is typed, and after. */
export const PLACE_ROWS_IDLE = 3;
export const PLACE_ROWS_TYPED = 6;
/** You are "in" a space within this distance. */
export const IN_SPACE_M = 120;
/** An event that starts within this time counts as "soon". */
export const SOON_MS = 12 * 60 * 60 * 1000;

/** A map or search place offered under "Other places": the picker shows it as given. */
export interface OtherPlace extends MeetingPlace { id: string; kind?: string; distance?: number }

export interface PlaceData {
  events: EventItem[];
  spaces: SpaceItem[];
  /** Other places (nearby or found by the search), in the order to show them. */
  places?: OtherPlace[];
  /** "Only the city": the city of your position or of your profile. */
  city?: MeetingPlace;
  /** "Country · Germany": only for posts, where it reveals the least. */
  country?: string;
  /** Your position, only when permission is granted. */
  here?: GeoPoint;
  now?: number;
  allow?: readonly PlaceChoiceKind[];
}

/** 0 = name starts with it, 1 = a word starts with it, 2 = the name contains it, 3 = another field does. */
export function nameMatch(query: string, name: string, others: (string | undefined)[] = []): number | null {
  const needle = foldSearch(query.trim());
  if (!needle) return 0;
  const folded = foldSearch(name);
  if (folded.startsWith(needle)) return 0;
  if (folded.split(/[\s\-–·,/&]+/).some((word) => word.startsWith(needle))) return 1;
  if (folded.includes(needle)) return 2;
  return others.some((field) => field && foldSearch(field).includes(needle)) ? 3 : null;
}

function eventTimes(event: EventItem): { start: number; end: number } | null {
  const start = event.startsAt ? Date.parse(event.startsAt) : NaN;
  if (Number.isNaN(start)) return null;
  const end = event.endsAt ? Date.parse(event.endsAt) : NaN;
  return { start, end: Number.isNaN(end) || end < start ? start + ASSUMED_EVENT_DURATION_MS : end };
}

/** 0 on now, 1 soon (within 12 h), 2 later, 3 ended, 4 no readable time. */
export function eventPhase(event: EventItem, now: number): number {
  // `event.live` only says the item came from the live core, not that it is on now.
  const times = eventTimes(event);
  if (!times) return 4;
  if (times.start <= now && now < times.end) return 0;
  if (now >= times.end) return 3;
  return times.start - now <= SOON_MS ? 1 : 2;
}

const eventMine = (event: EventItem) => event.rsvp?.mine === "going" || event.rsvp?.mine === "interested" || !!(event.going || event.interested || event.own);
const spaceMine = (space: SpaceItem, meId?: string) => !!(space.saved || space.own || (meId && space.visitors.includes(meId)));
const isPublic = (event: EventItem) => !event.audience || event.audience === "public";

function eventBadge(event: EventItem): string | undefined {
  const status = event.rsvp?.mine ?? (event.going ? "going" : event.interested ? "interested" : null);
  if (status === "going") return t("places.pickerGoing");
  if (status === "interested") return t("places.pickerInterested");
  return event.own ? t("places.pickerYours") : undefined;
}

function point(item: EventItem | SpaceItem): GeoPoint | undefined {
  // Only real coordinates: a guessed position must never put you "in" a space.
  return typeof item.latitude === "number" && typeof item.longitude === "number" ? { latitude: item.latitude, longitude: item.longitude } : undefined;
}

function eventRow(event: EventItem, live: boolean): PlaceRow {
  const mention = eventMention(event);
  const at = point(event);
  const place: MeetingPlace | undefined = event.addressHidden ? undefined
    : { name: event.venue || event.title, address: event.address || undefined, ...(at ?? {}), source: "search" };
  const when = live ? t("places.pickerOnNow") : mentionDate(mention.startsAt, [event.date, event.time.split("–")[0]].filter(Boolean).join(", "));
  return {
    key: `e:${event.id}`, choice: { kind: "event", mention, place, public: isPublic(event) },
    name: mention.name, detail: [when, event.venue].filter(Boolean).join(" · "),
    badge: eventBadge(event), live: live || undefined, icon: "event", image: event.image || undefined,
  };
}

function spaceRow(space: SpaceItem, meId: string | undefined, inside: boolean): PlaceRow {
  const mention = spaceMention(space);
  const at = point(space);
  const been = !!meId && space.visitors.includes(meId);
  return {
    key: `s:${space.id}`,
    choice: { kind: "space", mention, place: { name: space.title, address: space.address || undefined, city: space.city, ...(at ?? {}), source: "search" }, public: true },
    name: mention.name, detail: [inside ? t("places.pickerYoureHere") : space.category, mention.area].filter(Boolean).join(" · "),
    badge: space.saved ? t("places.pickerSaved") : been ? t("places.pickerBeenThere") : undefined, icon: "space", image: space.image || undefined,
  };
}

/**
 * The picker's rows for a query. Order (owner, 23 Dec 2026):
 * 1. Here now: the event on now at your position (yours first), then the space you are in.
 *    Without your position: events you joined that are on now.
 * 2. Events: on now (yours, then the others), then soon, then later; within each, yours first,
 *    then by name match, distance and start. Ended events only when searched for, last.
 * 3. Spaces: yours (saved, been there), then by name match and distance.
 * 4. "Only the city", then only the country (posts), then Other places (map search).
 * 5. With "text" allowed: the typed words as they are, always last.
 */
export function placeSections(query: string, data: PlaceData & { meId?: string; limit?: number }): PlaceSections {
  const now = data.now ?? Date.now();
  const allow = new Set(data.allow ?? ALL_PLACE_KINDS);
  const typed = !!query.trim();
  const limit = data.limit ?? (typed ? PLACE_ROWS_TYPED : PLACE_ROWS_IDLE);
  const distance = (item: EventItem | SpaceItem) => {
    const at = point(item);
    return data.here && at ? metres(data.here, at) : Number.MAX_SAFE_INTEGER;
  };
  const here: PlaceRow[] = [];
  const taken = new Set<string>();

  type RankedEvent = { event: EventItem; phase: number; mine: boolean; match: number; distance: number; start: number };
  const events: RankedEvent[] = [];
  if (allow.has("event")) {
    const seen = new Set<string>();
    for (const event of data.events) {
      if (event.dummy || event.cancelled || !event.title.trim() || seen.has(event.id)) continue;
      seen.add(event.id);
      const match = nameMatch(query, event.title, [event.venue, event.category, event.address]);
      if (match === null) continue;
      const phase = eventPhase(event, now);
      if (phase === 3 && !typed) continue;
      events.push({ event, phase, mine: eventMine(event), match, distance: distance(event), start: eventTimes(event)?.start ?? Number.MAX_SAFE_INTEGER });
    }
    // Here now: on now at your position; without it, the ones you joined.
    const onNow = events.filter(({ phase, mine, distance }) => phase === 0 && (data.here ? distance <= GATHERING_RADIUS_M : mine))
      .sort((a, b) => Number(b.mine) - Number(a.mine) || a.distance - b.distance || a.match - b.match);
    for (const entry of onNow) {
      here.push(eventRow(entry.event, true));
      taken.add(entry.event.id);
    }
  }

  type RankedSpace = { space: SpaceItem; mine: boolean; match: number; distance: number };
  const spaces: RankedSpace[] = [];
  if (allow.has("space")) {
    const seen = new Set<string>();
    for (const space of data.spaces) {
      if (space.dummy || !space.title.trim() || seen.has(space.id)) continue;
      seen.add(space.id);
      const match = nameMatch(query, space.title, [space.category, space.address, space.city]);
      if (match === null) continue;
      spaces.push({ space, mine: spaceMine(space, data.meId), match, distance: distance(space) });
    }
    const inside = data.here ? spaces.filter(({ distance }) => distance <= IN_SPACE_M).sort((a, b) => a.distance - b.distance)[0] : undefined;
    if (inside) {
      here.push(spaceRow(inside.space, data.meId, true));
      taken.add(inside.space.id);
    }
  }

  const eventRows = events.filter(({ event }) => !taken.has(event.id))
    .sort((a, b) => Math.min(a.phase, 3) - Math.min(b.phase, 3) || Number(b.mine) - Number(a.mine) || a.match - b.match
      || a.distance - b.distance || a.start - b.start || a.event.title.localeCompare(b.event.title))
    .slice(0, limit).map(({ event, phase }) => eventRow(event, phase === 0));
  const spaceRows = spaces.filter(({ space }) => !taken.has(space.id))
    .sort((a, b) => Number(b.mine) - Number(a.mine) || a.match - b.match || a.distance - b.distance || a.space.title.localeCompare(b.space.title))
    .slice(0, limit).map(({ space }) => spaceRow(space, data.meId, false));

  const cityName = data.city?.city ?? data.city?.name;
  const city = allow.has("city") && data.city && cityName && nameMatch(query, cityName, [data.city.country]) !== null
    ? { key: "city", choice: { kind: "city" as const, place: { ...data.city, name: cityName } }, name: t("places.pickerOnlyCity", { city: cityName }),
      detail: t("places.pickerOnlyCityDetail"), icon: "city" as const }
    : undefined;

  const country = data.country && nameMatch(query, data.country) !== null
    ? { key: "country", choice: { kind: "country" as const, place: { name: data.country, country: data.country, source: "typed" as const } }, name: t("composer.countryNamed", { country: data.country }),
      detail: "", icon: "country" as const }
    : undefined;

  // A space is often on the map under its own name too: it is listed once, as the space, with the
  // map's address and city where the space has none.
  let others = data.places ?? [];
  for (const { choice } of [...here, ...spaceRows]) {
    if (choice.kind !== "space" || !choice.place) continue;
    const merged = mergeGatheringVenue<MeetingPlace>(choice.place, others);
    choice.place = merged.gathering;
    others = merged.found as OtherPlace[];
  }
  const places = allow.has("place") ? others
    .filter((place) => nameMatch(query, place.name, [place.kind, place.address, place.city]) !== null)
    .slice(0, limit)
    .map((place): PlaceRow => ({
      key: `p:${place.id}`, choice: { kind: "place", place: stripPlace(place) }, name: place.name,
      detail: [place.kind, typeof place.distance === "number" ? distanceLabel(place.distance) : place.address ?? place.city].filter(Boolean).join(" · "),
      icon: "place",
    })) : [];

  const words = query.trim();
  const text: PlaceRow | undefined = allow.has("text") && words
    ? { key: "text", choice: { kind: "place", place: { name: words, source: "typed" } }, name: t("places.pickerUseText", { text: words }), detail: "", icon: "place" }
    : undefined;

  return { here: typed ? here : here.slice(0, 3), events: eventRows, spaces: spaceRows, city, country, places, text };
}

function stripPlace(place: OtherPlace): MeetingPlace {
  const { id: _id, kind: _kind, distance: _distance, ...rest } = place;
  return rest;
}

export function distanceLabel(metres: number) {
  return metres < 1000 ? t("places.pickerMetres", { count: Math.max(5, Math.round(metres / 5) * 5) })
    : t("places.pickerKilometres", { distance: (metres / 1000).toFixed(1) });
}

/** The rows in the order they are shown (keyboard and tests). */
export function placeRows(sections: PlaceSections): PlaceRow[] {
  return [...sections.here, ...sections.events, ...sections.spaces, ...(sections.city ? [sections.city] : []), ...(sections.country ? [sections.country] : []), ...sections.places, ...(sections.text ? [sections.text] : [])];
}

/** What a post stores for the core's Buffer text (`place_ref`). */
export function placeRef(choice: PlaceChoice): PostPlaceRef {
  if (choice.kind === "event" || choice.kind === "space")
    return { kind: choice.kind, id: choice.mention.id, name: choice.mention.name, city: choice.place?.city ?? choice.mention.area, public: choice.public };
  const city = choice.place.city;
  return choice.kind === "city"
    ? { kind: "city", name: city ?? choice.place.name, public: false }
    : { kind: "place", name: choice.place.name, ...(city ? { city } : {}), public: false };
}

/** The card under the post text: name and what it is. */
export function placeCard(choice: PlaceChoice): { name: string; detail: string; icon: PlaceRow["icon"] } {
  switch (choice.kind) {
    case "event": return { name: choice.mention.name, detail: [t("places.pickerEvent"), choice.mention.area].filter(Boolean).join(" · "), icon: "event" };
    case "space": return { name: choice.mention.name, detail: [t("places.pickerSpace"), choice.mention.area].filter(Boolean).join(" · "), icon: "space" };
    case "city": return { name: choice.place.city ?? choice.place.name, detail: t("places.pickerCityOnly"), icon: "city" };
    case "country": return { name: choice.place.name, detail: "", icon: "country" };
    default: return { name: choice.place.name, detail: [choice.place.address, choice.place.city].filter(Boolean).join(", "), icon: "place" };
  }
}
