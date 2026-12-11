/** Post location at a chosen precision (browser-local UI prototype). */
import { knownCity } from "./places";
import { placeText } from "./post-place-name";
import type { GeoPoint, MeetingPlace, Person, PostLocation } from "./types";

export type LocationChoice = "city" | "country" | "exact" | "none";

/** Approximate country centres for country-level posts (never the author's position). */
export const COUNTRY_CENTERS: Record<string, GeoPoint> = {
  denmark: { latitude: 56.2639, longitude: 9.5018 },
  france: { latitude: 46.2276, longitude: 2.2137 },
  germany: { latitude: 51.1657, longitude: 10.4515 },
  netherlands: { latitude: 52.1326, longitude: 5.2913 },
  portugal: { latitude: 39.3999, longitude: -8.2245 },
  spain: { latitude: 40.4637, longitude: -3.7492 },
};

/** City and country from the author's profile, so City/Country need no position at all. */
export function locationChoices(me: Pick<Person, "currentCity" | "homeCity" | "location" | "country">) {
  const city = me.currentCity || me.homeCity || me.location || undefined;
  const country = me.country || undefined;
  return {
    city: city && knownCity(city) ? { label: city, point: knownCity(city)! } : null,
    country: country && COUNTRY_CENTERS[country.toLocaleLowerCase("en")] ? { label: country, point: COUNTRY_CENTERS[country.toLocaleLowerCase("en")] } : null,
  };
}

/** Only the chosen precision is stored; "exact" keeps the spot rounded to about 1 m. */
export function postLocation(choice: LocationChoice, me: Pick<Person, "currentCity" | "homeCity" | "location" | "country">, exact?: GeoPoint | null, exactName?: string | null): PostLocation | undefined {
  const options = locationChoices(me);
  if (choice === "city" && options.city) return { precision: "city", label: options.city.label, ...options.city.point };
  if (choice === "country" && options.country) return { precision: "country", label: options.country.label, ...options.country.point };
  if (choice === "exact" && exact)
    // The place name comes from this device's lookup when the spot was chosen (post-place.ts).
    return { precision: "exact", label: exactName || "Exact spot", // i18n-ignore: stored sentinel (GENERIC_SPOT); shown through placeText
      latitude: Number(exact.latitude.toFixed(5)), longitude: Number(exact.longitude.toFixed(5)) };
  return undefined;
}

/** The core accepts labels up to 120 characters. */
const LABEL_MAX = 120;
const clip = (label: string) => [...label.trim()].slice(0, LABEL_MAX).join("");

/** "Venue, City" for a picked venue (just the venue when its city is unknown or the same). */
export function venueLabel(place: Pick<MeetingPlace, "name" | "city">) {
  return place.city && place.city !== place.name ? `${place.name}, ${place.city}` : place.name;
}

/**
 * A place from the shared place picker as an exact post location: a venue or a spot on the
 * map, rounded to about 1 m, labelled with its name. Places without a spot (typed only) have none.
 */
export function exactLocation(place: MeetingPlace, label = venueLabel(place)): PostLocation | undefined {
  if (typeof place.latitude !== "number" || typeof place.longitude !== "number") return undefined;
  return { precision: "exact", label: clip(label), latitude: Number(place.latitude.toFixed(5)), longitude: Number(place.longitude.toFixed(5)) };
}

/** A city-only post location: the city's centre, never the picked spot. */
export function cityLocation(label: string, centre: GeoPoint): PostLocation {
  return { precision: "city", label: clip(label), latitude: centre.latitude, longitude: centre.longitude };
}

/** A country-only post location at the country's centre, when this app knows it. */
export function countryLocation(name: string | undefined): PostLocation | undefined {
  const centre = name ? COUNTRY_CENTERS[name.toLocaleLowerCase("en")] : undefined;
  return name && centre ? { precision: "country", label: name, ...centre } : undefined;
}

export function locationText(location: PostLocation) {
  return placeText(location);
}
