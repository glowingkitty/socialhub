/**
 * Who appears on the People map (browser-local UI prototype). Only real home addresses,
 * never a guess from the home city:
 * - a contact you created, when you saved an address for it yourself;
 * - a SocialHub person who put a home address on their profile and shares it with you
 *   as a close friend (the demo treats close friends as mutual).
 * Everyone else stays in the grid only. Coordinates stay in memory and browser storage:
 * never in URLs or logs. In the real backend the address is end-to-end encrypted and
 * shared only through the close-friends audience key.
 */
import { CONTACT_PREFIX } from "./contact-cards";
import { distanceMetres } from "./places";
import type { GeoPoint, HomeAddress, Person, SavedContact, Visit } from "./types";

export interface MapPin extends GeoPoint {
  id: string;
  name: string;
  avatar: string;
  /** People: saved by you on a contact, or shared on a close friend's profile. Posts: the stored precision. */
  source: "contact" | "close-friend" | "city" | "country" | "exact";
  place: string;
  /** Status badge at the pin's bottom right: a home address (house). Posts have none. */
  badge?: "home";
}

const located = (address: HomeAddress | null | undefined): address is HomeAddress & GeoPoint =>
  !!address && typeof address.latitude === "number" && typeof address.longitude === "number";

/** A profile address is visible to you only as a close friend. */
export function visibleProfileAddress(person: Person): (HomeAddress & GeoPoint) | null {
  return person.closeFriend === true && located(person.homeAddress) ? person.homeAddress : null;
}

/** Pins for the people shown in the grid; everyone without a visible address is left out. */
export function mapPins(people: Person[], contacts: SavedContact[]): MapPin[] {
  const pins: MapPin[] = [];
  const seen = new Set<string>();
  for (const person of people) {
    if (seen.has(person.id)) continue;
    seen.add(person.id);
    const base = { id: person.id, name: person.name, avatar: person.avatar };
    if (person.id.startsWith(CONTACT_PREFIX)) {
      const address = contacts.find((item) => item.id === person.id.slice(CONTACT_PREFIX.length))?.homeAddress;
      if (located(address)) pins.push({ ...base, latitude: address.latitude, longitude: address.longitude, source: "contact", place: address.street ?? address.label, badge: "home" });
      continue;
    }
    const address = visibleProfileAddress(person);
    if (address) pins.push({ ...base, latitude: address.latitude, longitude: address.longitude, source: "close-friend", place: address.street ?? address.label, badge: "home" });
  }
  return pins;
}

/** Pins to fit on first view: those around the current city, else all of them. */
export function initialPins(pins: MapPin[], center: GeoPoint | undefined, radiusMetres = 80000) {
  if (!center) return pins;
  const near = pins.filter((pin) => distanceMetres(center, pin) <= radiusMetres);
  return near.length ? near : pins;
}

/**
 * "Visiting <city>" as you would see it: the person opted in, the visit hasn't ended and
 * isn't paused, and you are in its audience. Close friends only → only if they're your
 * close friend; people met (the default) → anyone you've met; nobody → hidden. Plain
 * followers never see it. City level only: the map gets the city's centre, never a spot.
 */
export function visibleVisit(person: Person, now = new Date()): Visit | null {
  const visit = person.visiting;
  if (!visit || visit.paused || visit.audience === "nobody") return null;
  if (!(Date.parse(visit.until) > now.getTime())) return null;
  if (!person.connected) return null;
  // Visiting means away from home: never a "visit" to the city someone lives in.
  if (person.homeCity && person.homeCity.split(",")[0].trim() === visit.city) return null;
  if (visit.audience === "close-friends" && person.closeFriend !== true) return null;
  return visit;
}

export interface Visitor {
  id: string;
  name: string;
  avatar: string;
  until: string;
  closeFriend: boolean;
}
export interface VisitorGroup extends GeoPoint {
  city: string;
  country?: string;
  visitors: Visitor[];
}

/** Visible visitors grouped by city (one circle per city), soonest departure first. */
export function visitorGroups(people: Person[], now = new Date()): VisitorGroup[] {
  const groups = new Map<string, VisitorGroup>();
  for (const person of people) {
    const visit = visibleVisit(person, now);
    if (!visit) continue;
    const key = `${visit.city}|${visit.country ?? ""}`;
    const group = groups.get(key) ?? { city: visit.city, country: visit.country, latitude: visit.latitude, longitude: visit.longitude, visitors: [] };
    group.visitors.push({ id: person.id, name: person.name, avatar: person.avatar, until: visit.until, closeFriend: person.closeFriend === true });
    groups.set(key, group);
  }
  for (const group of groups.values()) group.visitors.sort((a, b) => Date.parse(a.until) - Date.parse(b.until));
  return [...groups.values()];
}

/** "in Berlin until Tue" (today/tomorrow by name; a date beyond a week). */
export function visitLabel(city: string, until: string, now = new Date()) {
  const end = new Date(until);
  const days = Math.round((new Date(end).setHours(0, 0, 0, 0) - new Date(now).setHours(0, 0, 0, 0)) / 86400000);
  const when =
    days <= 0
      ? "today"
      : days === 1
        ? "tomorrow"
        : days < 7
          ? end.toLocaleDateString("en", { weekday: "short" })
          : end.toLocaleDateString("en", { day: "numeric", month: "short" });
  return `in ${city} until ${when}`;
}
