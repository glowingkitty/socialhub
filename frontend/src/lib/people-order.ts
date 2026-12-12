/**
 * The People page's default order ("Nearby", docs/specs/people-location.md): help people meet
 * new people while staying in touch with the ones they've met.
 *
 *   1. In town now: people you've met who are in your city but don't live there (visiting you),
 *      or, while you are away, people you've met who are in the city you are visiting.
 *   2. New people you haven't met yet, nearby first (one section per city, circle e), with
 *      more interests in common first inside each section.
 *   3. People you've met who live where you are now.
 *   4. People you've met in other cities (circles c and d).
 *
 * Runs on this device over local data only. The Apple app mirrors it in `PeopleOrder.swift`
 * with the same cases (`frontend/tests/unit/people-order.spec.ts`).
 */
import { CONTACT_PREFIX } from "./contact-cards";
import { cityOf, NEARBY_KM, relationOf } from "./circle-order";
import { distanceKm, type ListGroup } from "./list-groups";
import { knownCity } from "./places";
import type { Person } from "./types";

export type MetPlace = "inTown" | "local" | "elsewhere";

/** Where you are: your home city, the city you are in now, and whether that is a visit. */
export interface Whereabouts {
  home?: string;
  here: string;
  visiting: boolean;
}

const first = (city: string | null | undefined) => city?.split(",")[0].trim() || undefined;
const key = (city: string | undefined) => city?.toLocaleLowerCase("en") ?? "";

/** Same city, or both known and within NEARBY_KM (Berlin ↔ Potsdam). */
export function nearby(a: string | null | undefined, b: string | null | undefined): boolean {
  const left = first(a);
  const right = first(b);
  if (!left || !right) return false;
  if (key(left) === key(right)) return true;
  const one = knownCity(left);
  const two = knownCity(right);
  return !!one && !!two && distanceKm(one, two) <= NEARBY_KM;
}

export function whereaboutsOf(me: Person, fallback = "Berlin"): Whereabouts {
  const home = first(me.homeCity) ?? first(me.privateHomeCity);
  const here = first(me.currentCity) ?? home ?? fallback;
  return { home, here, visiting: !!home && !nearby(home, here) };
}

/** A connection's home: their private home city, else their public one. */
export function homeOf(person: Person): string | undefined {
  return first(person.privateHomeCity) ?? first(person.homeCity) ?? first(person.location);
}

/**
 * Where someone you've met stands relative to you. Saved contacts share no presence: their card
 * city is where they belong, never "in town now".
 */
export function metPlaceOf(person: Person, where: Whereabouts): MetPlace {
  const home = homeOf(person);
  if (person.id.startsWith(CONTACT_PREFIX)) return nearby(cityOf(person) ?? home, where.here) ? "local" : "elsewhere";
  const now = cityOf(person) ?? home;
  if (!nearby(now, where.here)) return "elsewhere";
  if (where.visiting) return "inTown";
  return home && !nearby(home, where.here) ? "inTown" : "local";
}

export interface OrderTexts {
  inTown: string;
  /** Kicker of "In town now": at home (visitors) or while visiting. */
  inTownKicker: (where: Whereabouts) => string;
  metLocal: string;
}

/**
 * Arrange circle sections (from `groupByCircles`, already ranked inside) into the default order.
 * Close friends come before others inside "In town now" and "met locally".
 */
export function peopleDefaultGroups<T>(
  groups: ListGroup<T>[],
  personOf: (item: T) => Person,
  where: Whereabouts,
  texts: OrderTexts,
): ListGroup<T>[] {
  const items = groups.flatMap((group) => group.items);
  const rank: Record<MetPlace, number> = { inTown: 0, local: 1, elsewhere: 2 };
  // Each person once among the met sections, in their best place (a saved contact can have a
  // card per city): close friends first, then the others, in the sections' order.
  const best = new Map<string, { item: T; place: MetPlace }>();
  for (const item of [
    ...items.filter((item) => relationOf(personOf(item)) === "close"),
    ...items.filter((item) => relationOf(personOf(item)) === "met"),
  ]) {
    const id = personOf(item).id;
    const place = metPlaceOf(personOf(item), where);
    const known = best.get(id);
    if (!known || rank[place] < rank[known.place]) best.set(id, { item, place });
  }
  const met = [...best.values()];
  const inTown = met.filter(({ place }) => place === "inTown").map(({ item }) => item);
  const local = met.filter(({ place }) => place === "local").map(({ item }) => item);
  const elsewhere = new Set(met.filter(({ place }) => place === "elsewhere").map(({ item }) => item));
  const newPeople = groups.filter(({ items }) => items.length && relationOf(personOf(items[0])) === "other");
  const elsewhereGroups = groups
    .map((group) => ({ ...group, items: group.items.filter((item) => elsewhere.has(item)) }))
    .filter(({ items }) => items.length);
  return [
    ...(inTown.length ? [{ key: "in-town", heading: { kicker: texts.inTownKicker(where), title: texts.inTown }, items: inTown }] : []),
    ...newPeople,
    ...(local.length ? [{ key: "met-local", heading: { kicker: where.here, title: texts.metLocal }, items: local }] : []),
    ...elsewhereGroups,
  ];
}
