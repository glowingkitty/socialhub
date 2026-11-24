/**
 * Saved contacts inside the People city grids (browser-local UI prototype).
 * A contact appears in a city's grid when one of its home cities is that city or
 * it was met there: home-city matches first, then met-there, newest first in each.
 */
import { ordered, type CircleContext, type PeopleCircle } from "./circles";
import { contactDisplayName } from "./demo";
import { firstGraphemes, wellFormed } from "./unicode";
import { photoUrl } from "./photo-store";
import type { Person, SavedContact } from "./types";

export const CONTACT_PREFIX = "contact:";
const normalize = (value: string | undefined) => value?.split(",")[0].trim().toLocaleLowerCase("en") ?? "";

function svgData(svg: string) {
  return `data:image/svg+xml;charset=utf-8,${encodeURIComponent(wellFormed(svg))}`;
}
export function initials(name: string) {
  const parts = name.replace(/^[@+]/, "").trim().split(/\s+/).filter(Boolean);
  return (parts.length > 1
    ? firstGraphemes(parts[0], 1).concat(firstGraphemes(parts[parts.length - 1], 1))
    : firstGraphemes(parts[0] ?? "?", 2)).join("").toUpperCase();
}
const placeholderCover = svgData('<svg xmlns="http://www.w3.org/2000/svg" width="320" height="320"><rect width="320" height="320" fill="#d9d4cc"/><circle cx="250" cy="70" r="120" fill="#ebe6de"/></svg>');
export function placeholderAvatar(name: string) {
  const text = initials(name).replace(/[<&>"]/g, "");
  return svgData(`<svg xmlns="http://www.w3.org/2000/svg" width="160" height="160"><rect width="160" height="160" fill="#eee6d9"/><text x="80" y="80" dy=".35em" text-anchor="middle" font-family="Lexend Deca, Arial, sans-serif" font-size="58" font-weight="600" fill="#6b5d50">${text}</text></svg>`);
}

/** Person-shaped card data so contacts reuse ProfileCard. */
export function contactPerson(contact: SavedContact): Person {
  const name = contactDisplayName(contact);
  const photo = photoUrl(contact.photoId);
  const city = contact.homeCities?.[0]?.split(",")[0].trim();
  return {
    id: `${CONTACT_PREFIX}${contact.id}`,
    name,
    handle: contact.accounts?.find((account) => account.handle)?.handle ?? "",
    location: city ?? contact.meetingPlace?.city ?? "",
    tagline: contact.meetingPlace?.name ? `Met at ${contact.meetingPlace.name}` : "",
    about: "",
    avatar: photo ?? placeholderAvatar(name),
    cover: photo ?? placeholderCover,
    connected: true,
    following: false,
    mutual: 0,
    interests: [],
    currentCity: city ?? null,
    homeCity: city,
    closeFriend: contact.closeFriend === true,
  };
}

export function contactCities(contact: SavedContact) {
  return {
    home: (contact.homeCities ?? []).map((city) => city.split(",")[0].trim()).filter(Boolean),
    met: contact.meetingPlace?.city?.split(",")[0].trim() || undefined,
  };
}

const newest = (a: SavedContact, b: SavedContact) => (b.addedAt ?? "").localeCompare(a.addedAt ?? "");

/** Contacts for one city: home-city matches first, then met there; newest first in each. */
export function contactsInCity(contacts: SavedContact[], city: string): SavedContact[] {
  const key = normalize(city);
  const home = contacts.filter((contact) => contactCities(contact).home.some((item) => normalize(item) === key)).sort(newest);
  const met = contacts
    .filter((contact) => !home.includes(contact) && normalize(contactCities(contact).met) === key)
    .sort(newest);
  return [...home, ...met];
}

/** Insert contacts at the start of matching city grids; add grids for new cities. */
export function placeContacts(groups: PeopleCircle[], contacts: SavedContact[], context: CircleContext): PeopleCircle[] {
  if (!contacts.length) return groups;
  const result = groups.map((group) => ({ ...group, people: [...group.people] }));
  const cities = new Map<string, string>();
  for (const contact of contacts) {
    const { home, met } = contactCities(contact);
    for (const city of [...home, ...(met ? [met] : [])]) if (!cities.has(normalize(city))) cities.set(normalize(city), city);
  }
  for (const [key, city] of cities) {
    let group = result.find((item) => item.city && normalize(item.city) === key);
    if (!group) {
      const local = key === normalize(context.city);
      group = { id: `current:${key}`, tier: local ? 1 : 2, city, title: city, distanceKm: local ? 0 : undefined, people: [] };
      result.push(group);
    }
    group.people.unshift(...contactsInCity(contacts, city).map(contactPerson));
  }
  const homeless = contacts.filter((contact) => {
    const { home, met } = contactCities(contact);
    return !home.length && !met;
  });
  if (homeless.length) {
    let group = result.find((item) => item.id === "met:unknown");
    if (!group) {
      group = { id: "met:unknown", tier: 3, title: "Location not shared", people: [] };
      result.push(group);
    }
    group.people.unshift(...homeless.sort(newest).map(contactPerson));
  }
  return ordered(result);
}
