/**
 * Saved contacts as People cards (browser-local UI prototype). In People they are people
 * you've met (or close friends) and follow the shared circle order (`circle-order.ts`).
 */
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
    // Where you know them from: a home city, else the city you met in.
    currentCity: city ?? (contact.meetingPlace?.city?.split(",")[0].trim() || null),
    homeCity: city,
    closeFriend: contact.closeFriend === true,
  };
}

/**
 * Contacts as People cards: one per city they belong to (home cities, then where you met).
 * Inside a city: home-city matches first, then met there, newest first in each (the shared
 * circle order keeps this order within a section).
 */
export function contactCards(contacts: SavedContact[]): Person[] {
  const entries = contacts.flatMap((contact): { person: Person; rank: number; addedAt: string }[] => {
    const { home, met } = contactCities(contact);
    const seen = new Set<string>();
    const cities = [...home.map((city) => ({ city, rank: 0 })), ...(met ? [{ city: met, rank: 1 }] : [])]
      .filter(({ city }) => !seen.has(normalize(city)) && !!seen.add(normalize(city)));
    const person = contactPerson(contact);
    return cities.length
      ? cities.map(({ city, rank }) => ({ person: { ...person, currentCity: city }, rank, addedAt: contact.addedAt ?? "" }))
      : [{ person: { ...person, currentCity: null }, rank: 0, addedAt: contact.addedAt ?? "" }];
  });
  return entries.sort((a, b) => a.rank - b.rank || b.addedAt.localeCompare(a.addedAt)).map(({ person }) => person);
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

