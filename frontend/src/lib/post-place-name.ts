/**
 * Post locations people can read and use (owner request, 29 Nov 2026):
 * - An exact spot is named on the author's device when they choose it: the venue and city when a
 *   named place is within a few dozen metres, otherwise the city (OpenStreetMap reverse lookup
 *   through Photon, like the add-contact place picker; lib/places.ts). Only the name and the
 *   rounded spot are stored in the post, so readers never send its coordinates anywhere.
 * - Tapping a post's place opens the Posts map centred there with that post's pin highlighted.
 */
import { KNOWN_CITIES, distanceMetres, PHOTON_URL } from "./places";
import type { GeoPoint, PostLocation } from "./types";
import { t } from "./i18n";

/** The label older posts stored for an exact spot before spots were named. */
export const GENERIC_SPOT = "Exact spot"; // i18n-ignore: stored label of older posts, compared as data
/** A named place this close to the spot is taken as where the post was written. */
export const VENUE_RADIUS_M = 60;

interface PhotonFeature {
  geometry?: { coordinates?: [number, number] };
  properties?: Record<string, string | undefined>;
}

const PLACE_KEYS = new Set(["amenity", "shop", "tourism", "leisure", "craft", "office", "club", "historic"]);
const SKIP = new Set(["bench", "waste_basket", "parking", "parking_space", "bicycle_parking", "recycling", "vending_machine", "post_box", "telephone", "toilets", "drinking_water", "atm", "charging_station", "parking_entrance", "grit_bin", "clock", "fountain"]);

/** "Venue, City" or "City" for a spot, from Photon reverse results (closest first). */
export function placeName(features: PhotonFeature[], spot: GeoPoint): string | null {
  let city: string | undefined;
  let venue: { name: string; distance: number } | null = null;
  for (const feature of features) {
    const props = feature.properties ?? {};
    const [lon, lat] = feature.geometry?.coordinates ?? [];
    city ??= props.osm_key === "place" && ["city", "town", "village"].includes(props.osm_value ?? "") ? props.name : props.city ?? props.town ?? props.village;
    if (!props.name || lat === undefined || lon === undefined || !PLACE_KEYS.has(props.osm_key ?? "") || SKIP.has(props.osm_value ?? "")) continue;
    const distance = distanceMetres(spot, { latitude: lat, longitude: lon });
    if (distance <= VENUE_RADIUS_M && (!venue || distance < venue.distance)) venue = { name: props.name, distance };
  }
  if (venue && city && venue.name !== city) return `${venue.name}, ${city}`;
  return venue?.name ?? city ?? null;
}

/** The closest city this app knows, within 40 km (offline fallback; no request). */
export function nearestKnownCity(spot: GeoPoint): string | null {
  let best: { name: string; distance: number } | null = null;
  for (const [name, point] of Object.entries(KNOWN_CITIES)) {
    const distance = distanceMetres(spot, point);
    if (distance <= 40_000 && (!best || distance < best.distance)) best = { name, distance };
  }
  return best ? best.name.replace(/\b\w/g, (c) => c.toUpperCase()) : null;
}

/** Name an exact spot on this device (one reverse lookup); falls back to the nearest known city. */
export async function nameSpot(spot: GeoPoint, signal?: AbortSignal): Promise<string> {
  try {
    const url = new URL("/reverse", PHOTON_URL);
    url.searchParams.set("lat", spot.latitude.toFixed(5));
    url.searchParams.set("lon", spot.longitude.toFixed(5));
    url.searchParams.set("lang", "en");
    url.searchParams.set("limit", "12");
    url.searchParams.set("radius", "0.2");
    const response = await fetch(url, { signal: signal ?? AbortSignal.timeout(6000) });
    if (response.ok) {
      const data = (await response.json()) as { features?: PhotonFeature[] };
      const name = placeName(data.features ?? [], spot);
      if (name) return name;
    }
  } catch {
    /* Offline or blocked: the fallback below. */
  }
  return nearestKnownCity(spot) ?? t("composer.pinnedSpot");
}

/** What a post's location says: a named place, never the generic "Exact spot". */
export function placeText(location: PostLocation): string {
  if (location.precision === "country") return t("composer.countryPlace", { country: location.label });
  if (location.precision === "exact" && location.label === GENERIC_SPOT) {
    const city = nearestKnownCity(location);
    return city ? t("composer.nearCity", { city }) : t("composer.pinnedSpot");
  }
  return location.label;
}

