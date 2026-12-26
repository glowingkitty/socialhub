/**
 * The one order for People and Posts ("Nearby first"): widening circles around the user.
 *
 *   a) Close friends nearby          (in or near the current city, nearest first)
 *   b) People you've met nearby
 *   c) Close friends in other cities (closest city first; "Around the world" last: somewhere, not known where)
 *   d) People you've met in other cities
 *   e) Everyone the user hasn't met: followed and discovered people and the demo filler
 *      (`demo-filler.ts`), always after every real connection
 *
 * Every circle splits into one section per city (kicker = circle, title = city). The order of
 * items inside a section is the caller's (People: shuffled once per visit; Posts: newest first).
 *
 * Close-friend status is private to the user: this runs on the device over local data only, and
 * nothing here is sent anywhere. The Apple app mirrors this module in `CircleOrder.swift`, with
 * the same cases in its tests (`frontend/tests/unit/circle-order.spec.ts`).
 */
import { isDemoFiller } from "./demo-filler";
import { distanceKm, type ListGroup } from "./list-groups";
import { knownCity } from "./places";
import type { GeoPoint, Person } from "./types";

/** "Nearby": the current city and anything within this distance of it (Berlin ↔ Potsdam). */
export const NEARBY_KM = 50;

export type Relation = "close" | "met" | "other";
/** a–e above. */
export type Circle = 0 | 1 | 2 | 3 | 4;

/** Close friend, met, or not met (filler is never a connection, whatever its data says). */
export function relationOf(person: Person | undefined): Relation {
  if (!person || isDemoFiller(person) || !person.connected) return "other";
  return person.closeFriend ? "close" : "met";
}

/**
 * The city used for ordering. Connections share where they are now; for people the user hasn't
 * met only the public home city is used, so following someone never reveals their presence.
 */
export function cityOf(person: Person): string | undefined {
  const city = relationOf(person) === "other"
    ? person.homeCity ?? person.location
    : person.currentCity;
  return city?.split(",")[0].trim() || undefined;
}

const key = (city: string | undefined) => city?.trim().toLocaleLowerCase("en") ?? "";

export interface Placement {
  circle: Circle;
  relation: Relation;
  city?: string;
  /** km from the current city (0 = the current city); undefined when unknown. */
  distanceKm?: number;
  nearby: boolean;
}

export function placementOf(person: Person, here: string, from?: GeoPoint): Placement {
  const relation = relationOf(person);
  const city = cityOf(person);
  const origin = knownCity(here) ?? from;
  const centre = city ? knownCity(city) : undefined;
  const distance = !city ? undefined
    : key(city) === key(here) ? 0
    : origin && centre ? Math.round(distanceKm(origin, centre))
    // People directory entries carry the server's distance between the two city centres.
    : person.distanceKm != null ? Math.round(person.distanceKm) : undefined;
  const nearby = distance !== undefined && distance <= NEARBY_KM;
  const circle: Circle = relation === "other" ? 4
    : relation === "close" ? (nearby ? 0 : 2)
    : nearby ? 1 : 3;
  return { circle, relation, city, distanceKm: distance, nearby };
}

type Noun = "people" | "posts";
/** Section kickers: [placed in a city, location unknown]; circle e also has its nearby variant. */
const KICKERS: Record<Noun, Record<Circle, [string, string]> & { otherNearby: string }> = {
  people: {
    0: ["Close friends nearby", "Close friends nearby"],
    1: ["People you've met nearby", "People you've met nearby"],
    2: ["Close friends in other cities", "Close friends"],
    3: ["People you've met in other cities", "People you've met"],
    4: ["Other people", "Other people"],
    otherNearby: "Other people nearby",
  },
  posts: {
    0: ["Posts from close friends nearby", "Posts from close friends nearby"],
    1: ["Posts from people you've met nearby", "Posts from people you've met nearby"],
    2: ["Posts from close friends in other cities", "Posts from close friends"],
    3: ["Posts from people you've met in other cities", "Posts from people you've met"],
    4: ["Posts from other people", "Posts from other people"],
    otherNearby: "Posts from other people nearby",
  },
};

export function circleHeading(noun: Noun, place: Placement) {
  const [placed, unplaced] = KICKERS[noun][place.circle];
  return {
    kicker: place.circle === 4 && place.nearby ? KICKERS[noun].otherNearby : place.city ? placed : unplaced,
    title: place.city ?? "Around the world", // i18n-ignore: canonical text, shown through circleText()
  };
}

interface Section<T> extends ListGroup<T> {
  circle: Circle;
  nearby: boolean;
}

/**
 * Group items (people, or posts by their author) into the circles a–e, one section per city.
 * Inside a circle: nearby sections first, then by distance (unknown last), then A–Z.
 */
export function groupByCircles<T>(noun: Noun, items: T[], personOf: (item: T) => Person | undefined, here: string, from?: GeoPoint): ListGroup<T>[] {
  const sections = new Map<string, Section<T>>();
  for (const item of items) {
    const person = personOf(item);
    if (!person) continue;
    const place = placementOf(person, here, from);
    const id = `circle-${"abcde"[place.circle]}:${place.city ? `city:${key(place.city)}` : "unplaced"}`;
    let section = sections.get(id);
    if (!section) {
      section = {
        key: id,
        circle: place.circle,
        nearby: place.nearby,
        city: place.city,
        distanceKm: place.distanceKm,
        heading: circleHeading(noun, place),
        items: [],
      };
      sections.set(id, section);
    }
    section.items.push(item);
  }
  return [...sections.values()].sort((a, b) =>
    a.circle - b.circle ||
    Number(b.nearby) - Number(a.nearby) ||
    (a.distanceKm ?? Infinity) - (b.distanceKm ?? Infinity) ||
    (a.city ?? "\uffff").localeCompare(b.city ?? "\uffff"),
  ).map(({ circle: _circle, nearby: _nearby, ...group }) => group);
}
