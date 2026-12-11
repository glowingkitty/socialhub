/**
 * Who appears on the People map (Marco, 7 Dec 2026; docs/specs/people-map.md). Three kinds of
 * pins, each with its own badge so a place is never mistaken for another:
 * - Home (house): a contact you created with an address you saved yourself, or a SocialHub
 *   person whose profile address they share with you (their choice: close friends only, the
 *   default, or everyone they've met). Never a guess from the home city.
 * - Current location: the centre of a connected person’s explicitly shared current city.
 * - Where you met (handshake): everyone you've met, at the place you met, when it has a map
 *   point. One place per person (the first meeting); its date shows on tap.
 * Everyone else stays in the grid only. Coordinates stay in memory and browser storage:
 * never in URLs or logs. In the real backend the profile address reaches only the people the
 * owner allows, inside their end-to-end encrypted peer card, and where you met is shared only
 * between the two of you.
 */
import { CONTACT_PREFIX } from "./contact-cards";
import { distanceMetres, knownCity } from "./places";
import { privateRecordFor } from "./private-messengers";
import { cityOf, relationOf } from "./circle-order";
import type { GeoPoint, HomeAddress, MeetingPlace, Person, SavedContact } from "./types";

export interface MapPin extends GeoPoint {
  id: string;
  name: string;
  avatar: string;
  /** People: saved by you on a contact, shared on a profile, or where you met. Posts: the stored precision. */
  source: "contact" | "close-friend" | "met" | "city" | "country" | "exact";
  /** People: the person this pin opens (the pin id may carry a kind suffix). */
  personId?: string;
  /** Where you met: the place's name and date (ISO; may be missing), shown on tap. */
  met?: { name: string; date?: string };
  place: string;
  created?: number;
  latest?: boolean;
  /** Posts: the post whose place was tapped (post-place.ts); its pin stands out. */
  highlight?: boolean;
  /** Badge at the pin's bottom right: home (house), current city (location), or where you met (handshake). Posts have none. */
  badge?: keyof MapLayers;
}

/** Which pin kinds the People map shows (legend toggles, remembered on this device). */
export interface MapLayers { home: boolean; met: boolean; current: boolean }
export const ALL_LAYERS: MapLayers = { home: true, met: true, current: true };
const LAYERS_KEY = "socialhub.peopleMapLayers";

export function loadLayers(): MapLayers {
  try {
    const saved = JSON.parse(localStorage.getItem(LAYERS_KEY) ?? "null");
    if (saved && typeof saved.home === "boolean" && typeof saved.met === "boolean") return { home: saved.home, met: saved.met, current: saved.current !== false };
  } catch { /* storage unavailable or damaged: show everything */ }
  return { ...ALL_LAYERS };
}

export function saveLayers(layers: MapLayers) {
  try {
    if (layers.home && layers.met && layers.current) localStorage.removeItem(LAYERS_KEY);
    else localStorage.setItem(LAYERS_KEY, JSON.stringify(layers));
  } catch { /* not remembered */ }
}

const located = (address: HomeAddress | null | undefined): address is HomeAddress & GeoPoint =>
  !!address && typeof address.latitude === "number" && typeof address.longitude === "number";

const placed = (place: MeetingPlace | null | undefined): place is MeetingPlace & GeoPoint =>
  !!place && typeof place.latitude === "number" && typeof place.longitude === "number";

/**
 * A profile address reaches you only if its owner allows it: close friends only (the default),
 * or everyone they've met. The demo treats close friends as mutual; the real backend never
 * delivers an address you may not see.
 */
export function sharedProfileAddress(person: Person): HomeAddress | null {
  if (relationOf(person) === "other" || !person.homeAddress) return null;
  const everyoneMet = person.homeAddressVisibility === "met";
  return everyoneMet || person.closeFriend === true ? person.homeAddress : null;
}

/** The shared profile address when it has a map point (typed addresses have none). */
export function visibleProfileAddress(person: Person): (HomeAddress & GeoPoint) | null {
  const address = sharedProfileAddress(person);
  return located(address) ? address : null;
}

/** Where you met someone you've met: your linked private record first, else their profile's place. */
export function meetingPlaceOf(person: Person, contacts: SavedContact[]): (MeetingPlace & GeoPoint) | null {
  if (person.id.startsWith(CONTACT_PREFIX)) {
    const place = contacts.find((item) => item.id === person.id.slice(CONTACT_PREFIX.length))?.meetingPlace;
    return placed(place) ? place : null;
  }
  if (relationOf(person) === "other") return null;
  const record = privateRecordFor(person.id, contacts)?.meetingPlace;
  if (record) return placed(record) ? record : null;
  return placed(person.meetingPlace) ? person.meetingPlace : null;
}

/** Pins for the people shown in the grid with a visible location. */
export function mapPins(people: Person[], contacts: SavedContact[], layers: MapLayers = ALL_LAYERS): MapPin[] {
  const pins: MapPin[] = [];
  const seen = new Set<string>();
  for (const person of people) {
    if (seen.has(person.id)) continue;
    seen.add(person.id);
    const base = { id: person.id, personId: person.id, name: person.name, avatar: person.avatar };
    const address = person.id.startsWith(CONTACT_PREFIX)
      ? contacts.find((item) => item.id === person.id.slice(CONTACT_PREFIX.length))?.homeAddress
      : visibleProfileAddress(person);
    if (layers.home && located(address))
      pins.push({ ...base, latitude: address.latitude, longitude: address.longitude, source: person.id.startsWith(CONTACT_PREFIX) ? "contact" : "close-friend", place: address.street ?? address.label, badge: "home" });
    // Contact cards also carry a city for ordering, derived from home or meeting data.
    const currentCity = layers.current && !person.id.startsWith(CONTACT_PREFIX) && relationOf(person) !== "other"
      ? cityOf(person) : undefined;
    const current = knownCity(currentCity);
    if (current && currentCity)
      pins.push({ ...base, ...current, id: `${person.id}#current`, source: "city", place: currentCity, badge: "current" });
    const met = layers.met ? meetingPlaceOf(person, contacts) : null;
    if (met) {
      const name = met.name?.trim() || met.city?.trim() || "";
      pins.push({ ...base, id: `${person.id}#met`, latitude: met.latitude, longitude: met.longitude, source: "met", place: name, badge: "met", met: { name, date: met.date } });
    }
  }
  return pins;
}

/** The pin kinds present before filtering (the legend shows only these). */
export function pinKinds(people: Person[], contacts: SavedContact[]) {
  const all = mapPins(people, contacts);
  return { home: all.some((pin) => pin.badge === "home"), met: all.some((pin) => pin.badge === "met"), current: all.some((pin) => pin.badge === "current") };
}

/** Pins to fit on first view: those around the current city, else all of them. */
export function initialPins(pins: MapPin[], center: GeoPoint | undefined, radiusMetres = 80000) {
  if (!center) return pins;
  const near = pins.filter((pin) => distanceMetres(center, pin) <= radiusMetres);
  return near.length ? near : pins;
}
