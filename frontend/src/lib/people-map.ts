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
import type { GeoPoint, HomeAddress, Person, SavedContact } from "./types";

export interface MapPin extends GeoPoint {
  id: string;
  name: string;
  avatar: string;
  /** People: saved by you on a contact, or shared on a close friend's profile. Posts: the stored precision. */
  source: "contact" | "close-friend" | "city" | "country" | "exact";
  place: string;
  created?: number;
  latest?: boolean;
  /** Posts: the post whose place was tapped (post-place.ts); its pin stands out. */
  highlight?: boolean;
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
