/**
 * Place lookup for the add-contact prototype, using public OpenStreetMap services:
 * - Overpass (overpass-api.de) for named places near the current position; when the
 *   public instance is overloaded (502/timeouts are common), Photon reverse lookup
 *   lists nearby named places instead,
 * - Photon (photon.komoot.io) for search-as-you-type and reverse city lookup,
 * - OSM standard tiles (tile.openstreetmap.org) for small map previews.
 * Nominatim is deliberately not used: its usage policy forbids autocomplete.
 * These public endpoints are fine for a low-traffic prototype only; production
 * needs self-hosted tiles and geocoding (see docs/reports/add-contact-flow.md).
 * Requests are sent only after the user taps a place field or types a query.
 */
import type { GeoPoint, HomeAddress, MeetingPlace } from "./types";

export const OVERPASS_URL = "https://overpass-api.de/api/interpreter";
export const PHOTON_URL = "https://photon.komoot.io";
export const TILE_URL = "https://tile.openstreetmap.org";
export const OSM_ATTRIBUTION = "© OpenStreetMap contributors";

export interface NearbyPlace extends MeetingPlace {
  id: string;
  kind: string;
  distance: number;
}

const PLACE_KEYS = ["amenity", "shop", "leisure", "tourism", "craft", "office", "club", "historic"];
const SKIP_VALUES = new Set(["bench", "waste_basket", "parking", "parking_space", "bicycle_parking", "recycling", "vending_machine", "post_box", "telephone", "toilets", "drinking_water", "atm", "charging_station", "parking_entrance", "grit_bin", "clock", "fountain", "hunting_stand"]);

/** Great-circle distance in metres. */
export function distanceMetres(a: { latitude: number; longitude: number }, b: { latitude: number; longitude: number }) {
  const rad = Math.PI / 180;
  const dLat = (b.latitude - a.latitude) * rad;
  const dLon = (b.longitude - a.longitude) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.latitude * rad) * Math.cos(b.latitude * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.sqrt(h));
}

interface OverpassElement {
  type: string;
  id: number;
  lat?: number;
  lon?: number;
  center?: { lat: number; lon: number };
  tags?: Record<string, string>;
}

const OVERPASS_TIMEOUT_MS = 7000;

/** Abort when either the caller's signal fires or the timeout passes. */
function withTimeout(signal: AbortSignal | undefined, ms: number) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), ms);
  const stop = () => controller.abort();
  signal?.addEventListener("abort", stop, { once: true });
  return { signal: controller.signal, done: () => { clearTimeout(timer); signal?.removeEventListener("abort", stop); } };
}

/** Named places near a position, closest first: Overpass, falling back to Photon. */
export async function nearbyPlaces(latitude: number, longitude: number, signal?: AbortSignal, radius = 150): Promise<NearbyPlace[]> {
  const limited = withTimeout(signal, OVERPASS_TIMEOUT_MS);
  try {
    const places = await overpassPlaces(latitude, longitude, limited.signal, radius);
    if (places.length) return places;
  } catch (error) {
    if (signal?.aborted) throw error;
  } finally {
    limited.done();
  }
  return photonNearby(latitude, longitude, signal);
}

/** Overpass: named shops, venues and services within `radius` metres. */
export async function overpassPlaces(latitude: number, longitude: number, signal?: AbortSignal, radius = 150): Promise<NearbyPlace[]> {
  const around = `(around:${radius},${latitude.toFixed(6)},${longitude.toFixed(6)})`;
  const query = `[out:json][timeout:8];(${PLACE_KEYS.map((key) => `nwr${around}[name][${key}];`).join("")});out center tags 60;`;
  const response = await fetch(OVERPASS_URL, {
    method: "POST",
    body: new URLSearchParams({ data: query }),
    signal,
  });
  if (!response.ok) throw new Error(`overpass ${response.status}`);
  const data = (await response.json()) as { elements?: OverpassElement[] };
  const here = { latitude, longitude };
  const seen = new Set<string>();
  const places: NearbyPlace[] = [];
  for (const element of data.elements ?? []) {
    const tags = element.tags ?? {};
    const lat = element.lat ?? element.center?.lat;
    const lon = element.lon ?? element.center?.lon;
    const key = PLACE_KEYS.find((name) => tags[name]);
    if (!tags.name || lat === undefined || lon === undefined || !key || SKIP_VALUES.has(tags[key])) continue;
    const dedupe = `${tags.name.toLocaleLowerCase()}|${Math.round(lat * 2000)}|${Math.round(lon * 2000)}`;
    if (seen.has(dedupe)) continue;
    seen.add(dedupe);
    const street = [tags["addr:street"], tags["addr:housenumber"]].filter(Boolean).join(" ");
    places.push({
      id: `${element.type}/${element.id}`,
      name: tags.name,
      kind: tags[key].replace(/_/g, " "),
      category: tags[key].replace(/_/g, " "),
      streetAddress: street || undefined,
      postcode: tags["addr:postcode"],
      osmId: `${element.type}/${element.id}`,
      address: street || undefined,
      city: tags["addr:city"],
      latitude: lat,
      longitude: lon,
      distance: Math.round(distanceMetres(here, { latitude: lat, longitude: lon })),
      source: "nearby",
    });
  }
  return places.sort((a, b) => a.distance - b.distance).slice(0, 12);
}

/** Photon reverse lookup listing nearby named places (fallback for Overpass). */
export async function photonNearby(latitude: number, longitude: number, signal?: AbortSignal): Promise<NearbyPlace[]> {
  const features = await photon("/reverse", { lat: String(latitude), lon: String(longitude), lang: "en", limit: "20" }, signal);
  const here = { latitude, longitude };
  const seen = new Set<string>();
  const places: NearbyPlace[] = [];
  for (const feature of features) {
    const props = feature.properties ?? {};
    const [lon, lat] = feature.geometry?.coordinates ?? [];
    const place = photonPlace(feature);
    if (!place || !props.name || lat === undefined || lon === undefined || !PLACE_KEYS.includes(props.osm_key ?? "") || SKIP_VALUES.has(props.osm_value ?? "")) continue;
    if (seen.has(props.name.toLocaleLowerCase())) continue;
    seen.add(props.name.toLocaleLowerCase());
    const street = [props.street, props.housenumber].filter(Boolean).join(" ");
    places.push({
      id: `photon/${props.osm_type ?? ""}${props.osm_id ?? places.length}`,
      ...place,
      name: props.name,
      kind: (props.osm_value ?? props.osm_key ?? "place").replace(/_/g, " "),
      address: street || undefined,
      city: props.city,
      country: props.country,
      latitude: lat,
      longitude: lon,
      distance: Math.round(distanceMetres(here, { latitude: lat, longitude: lon })),
      source: "nearby",
    });
  }
  return places.sort((a, b) => a.distance - b.distance).slice(0, 12);
}

interface PhotonFeature {
  geometry?: { coordinates?: [number, number] };
  properties?: Record<string, string | undefined>;
}

/** "Berlin, Germany" from Photon properties (city, town or village level). */
export function cityLabel(properties: Record<string, string | undefined>) {
  const placeLevel = ["city", "town", "village", "locality"].includes(properties.type ?? "") || properties.osm_key === "place";
  const city = placeLevel ? properties.name : properties.city ?? properties.town ?? properties.village;
  if (!city) return undefined;
  return properties.country && properties.country !== city ? `${city}, ${properties.country}` : city;
}

function photonPlace(feature: PhotonFeature): MeetingPlace | null {
  const props = feature.properties ?? {};
  const [longitude, latitude] = feature.geometry?.coordinates ?? [];
  const name = props.name ?? [props.street, props.housenumber].filter(Boolean).join(" ");
  if (!name) return null;
  const street = [props.street, props.housenumber].filter(Boolean).join(" ");
  const city = cityLabel(props);
  const osmType = { N: "node", W: "way", R: "relation" }[props.osm_type as "N" | "W" | "R"];
  return {
    name,
    category: (props.osm_value ?? props.type)?.replace(/_/g, " "),
    streetAddress: street || undefined,
    postcode: props.postcode,
    osmId: osmType && props.osm_id ? `${osmType}/${props.osm_id}` : undefined,
    address: [street !== name ? street : "", props.city && props.city !== name ? props.city : ""].filter(Boolean).join(", ") || undefined,
    city: city?.split(", ")[0],
    country: props.country,
    latitude,
    longitude,
    source: "search",
  };
}

async function photon(path: string, params: Record<string, string | string[]>, signal?: AbortSignal): Promise<PhotonFeature[]> {
  const url = new URL(path, PHOTON_URL);
  for (const [key, value] of Object.entries(params))
    for (const item of Array.isArray(value) ? value : [value]) url.searchParams.append(key, item);
  const response = await fetch(url, { signal });
  if (!response.ok) throw new Error(`photon ${response.status}`);
  const data = (await response.json()) as { features?: PhotonFeature[] };
  return data.features ?? [];
}

/** Search-as-you-type places, biased to `near` when known. */
export async function searchPlaces(query: string, near?: { latitude: number; longitude: number }, signal?: AbortSignal): Promise<MeetingPlace[]> {
  const bias: Record<string, string> = near ? { lat: String(near.latitude), lon: String(near.longitude) } : {};
  const features = await photon("/api/", { q: query, limit: "6", lang: "en", ...bias }, signal);
  return features.map(photonPlace).filter((place): place is MeetingPlace => !!place);
}

/**
 * City and area ("Mitte") of an already coarsened point (own-location.ts): Photon reverse
 * lookup. Only a rounded point is ever sent; callers fall back to the fixture cities offline.
 */
export async function reverseArea(point: GeoPoint, signal?: AbortSignal): Promise<{ city: string; area?: string; country?: string } | undefined> {
  const limited = withTimeout(signal, 5000);
  try {
    const [feature] = await photon("/reverse", { lat: point.latitude.toFixed(2), lon: point.longitude.toFixed(2), lang: "en", limit: "1" }, limited.signal);
    const props = feature?.properties ?? {};
    const city = props.city ?? props.town ?? props.village ?? (props.osm_key === "place" ? props.name : undefined);
    if (!city) return undefined;
    const area = props.district ?? props.locality;
    return { city, area: area && area !== city ? area : undefined, country: props.country };
  } finally {
    limited.done();
  }
}

export interface CityOption extends GeoPoint {
  /** "City, Country" */
  label: string;
}

/** City suggestions normalised to "City, Country", with the city's coordinates for the People map. */
export async function searchCities(query: string, signal?: AbortSignal): Promise<CityOption[]> {
  const features = await photon(
    "/api/",
    { q: query, limit: "6", lang: "en", osm_tag: ["place:city", "place:town", "place:village"] },
    signal,
  );
  const options: CityOption[] = [];
  for (const feature of features) {
    const label = cityLabel(feature.properties ?? {});
    const [longitude, latitude] = feature.geometry?.coordinates ?? [];
    if (label && latitude !== undefined && longitude !== undefined && !options.some((option) => option.label === label))
      options.push({ label, latitude, longitude });
  }
  return options;
}

export interface ShownPlaceOption extends GeoPoint {
  city: string;
  area?: string;
  country?: string;
}

/** Cities and city areas ("Berlin Kreuzberg") for "where you are shown" (Photon). */
export async function searchShownPlaces(query: string, signal?: AbortSignal): Promise<ShownPlaceOption[]> {
  const features = await photon(
    "/api/",
    { q: query, limit: "8", lang: "en", osm_tag: ["place:city", "place:town", "place:village", "place:suburb", "place:quarter", "place:borough"] },
    signal,
  );
  const options: ShownPlaceOption[] = [];
  for (const feature of features) {
    const props = feature.properties ?? {};
    const [longitude, latitude] = feature.geometry?.coordinates ?? [];
    if (!props.name || latitude === undefined || longitude === undefined) continue;
    const isArea = ["suburb", "quarter", "borough", "district"].includes(props.osm_value ?? props.type ?? "");
    const city = isArea ? props.city : props.name;
    if (!city) continue;
    const option = { city, area: isArea ? props.name : undefined, country: props.country, latitude, longitude };
    if (!options.some((item) => item.city === option.city && item.area === option.area)) options.push(option);
  }
  return options;
}

/**
 * Approximate centres of the fixture cities, so the People map can place people by
 * home city without any lookup. Contacts store the point of cities chosen in the form.
 */
export const KNOWN_CITIES: Record<string, GeoPoint> = {
  aarhus: { latitude: 56.1629, longitude: 10.2039 },
  berlin: { latitude: 52.52, longitude: 13.405 },
  bremen: { latitude: 53.0793, longitude: 8.8017 },
  cologne: { latitude: 50.9375, longitude: 6.9603 },
  copenhagen: { latitude: 55.6761, longitude: 12.5683 },
  dresden: { latitude: 51.0504, longitude: 13.7373 },
  hamburg: { latitude: 53.5511, longitude: 9.9937 },
  hannover: { latitude: 52.3759, longitude: 9.732 },
  leipzig: { latitude: 51.3397, longitude: 12.3731 },
  lisbon: { latitude: 38.7223, longitude: -9.1393 },
  munich: { latitude: 48.1351, longitude: 11.582 },
  porto: { latitude: 41.1579, longitude: -8.6291 },
  potsdam: { latitude: 52.3906, longitude: 13.0645 },
};
export function knownCity(label: string | undefined | null): GeoPoint | undefined {
  return label ? KNOWN_CITIES[label.split(",")[0].trim().toLocaleLowerCase("en")] : undefined;
}

/** Centre of a "City, Country" label: the fixture table, else Photon city search. */
export async function cityPoint(label: string, signal?: AbortSignal): Promise<GeoPoint | undefined> {
  const known = knownCity(label);
  if (known) return known;
  const options = await searchCities(label, signal);
  const key = label.toLocaleLowerCase("en");
  const match = options.find((option) => option.label.toLocaleLowerCase("en") === key) ?? options.find((option) => key.startsWith(option.label.split(",")[0].toLocaleLowerCase("en")));
  return match ? { latitude: match.latitude, longitude: match.longitude } : undefined;
}

/** "Oranienstraße 12, 10999 Berlin, Germany" from Photon address properties. */
export function addressLabel(address: Pick<HomeAddress, "street" | "housenumber" | "postcode" | "city" | "country">) {
  const street = [address.street, address.housenumber].filter(Boolean).join(" ");
  const town = [address.postcode, address.city].filter(Boolean).join(" ");
  return [street, town, address.country].filter(Boolean).join(", ");
}

/**
 * Street-level address suggestions (houses and streets). The typed text goes to the
 * public Photon instance: acceptable for the demo only; production needs self-hosted
 * or on-device geocoding. Never log the query or the results.
 */
export async function searchAddresses(query: string, near?: GeoPoint, signal?: AbortSignal): Promise<HomeAddress[]> {
  const bias: Record<string, string> = near ? { lat: String(near.latitude), lon: String(near.longitude) } : {};
  const features = await photon("/api/", { q: query, limit: "6", lang: "en", layer: ["house", "street"], ...bias }, signal);
  const results: HomeAddress[] = [];
  for (const feature of features) {
    const props = feature.properties ?? {};
    const [longitude, latitude] = feature.geometry?.coordinates ?? [];
    const street = props.street ?? (props.type === "street" ? props.name : undefined);
    if (!street || latitude === undefined || longitude === undefined) continue;
    const fields = { street, housenumber: props.housenumber, postcode: props.postcode, city: props.city ?? props.town ?? props.village, country: props.country };
    const label = addressLabel(fields);
    if (results.some((result) => result.label === label)) continue;
    results.push({ label, ...Object.fromEntries(Object.entries(fields).filter(([, value]) => value)), latitude, longitude, source: "search" });
  }
  return results;
}

/** "City, Country" of an address, when it carries both. */
export function addressCity(address: HomeAddress | null | undefined) {
  return address?.city ? (address.country ? `${address.city}, ${address.country}` : address.city) : undefined;
}

/**
 * Link that opens an address in the device's maps app: Apple Maps on iPhone/iPad/Mac,
 * a geo: intent on Android (Google Maps or any maps app), OpenStreetMap elsewhere.
 * Only built when the user taps; the address leaves the device only then.
 */
export function mapsHref(address: Pick<HomeAddress, "label" | "latitude" | "longitude">, userAgent = typeof navigator === "undefined" ? "" : navigator.userAgent) {
  const located = typeof address.latitude === "number" && typeof address.longitude === "number";
  const point = located ? `${address.latitude!.toFixed(6)},${address.longitude!.toFixed(6)}` : "";
  const label = encodeURIComponent(address.label);
  if (/iPhone|iPad|iPod|Macintosh/.test(userAgent))
    return located ? `https://maps.apple.com/?ll=${point}&q=${label}` : `https://maps.apple.com/?q=${label}`;
  if (/Android/.test(userAgent)) return located ? `geo:${point}?q=${point}(${label})` : `geo:0,0?q=${label}`;
  return located
    ? `https://www.openstreetmap.org/?mlat=${address.latitude!.toFixed(6)}&mlon=${address.longitude!.toFixed(6)}#map=18/${point.replace(",", "/")}`
    : `https://www.openstreetmap.org/search?query=${label}`;
}

/** City of a position as "City, Country" via Photon reverse geocoding. */
export async function cityAt(latitude: number, longitude: number, signal?: AbortSignal): Promise<string | undefined> {
  const [feature] = await photon("/reverse", { lat: String(latitude), lon: String(longitude), lang: "en" }, signal);
  return feature ? cityLabel(feature.properties ?? {}) : undefined;
}

/** "City, Country" for a chosen meeting place, when it carries a city. */
export function placeCity(place: MeetingPlace | null | undefined) {
  if (!place?.city) return undefined;
  return place.country ? `${place.city}, ${place.country}` : place.city;
}

/** Fractional OSM tile coordinates for a position at `zoom`. */
export function tilePosition(latitude: number, longitude: number, zoom: number) {
  const scale = 2 ** zoom;
  const lat = (Math.max(-85.0511, Math.min(85.0511, latitude)) * Math.PI) / 180;
  return {
    x: ((longitude + 180) / 360) * scale,
    y: ((1 - Math.log(Math.tan(lat) + 1 / Math.cos(lat)) / Math.PI) / 2) * scale,
  };
}

/** Geolocation as a promise; rejects with the GeolocationPositionError. */
export function currentPosition(options: PositionOptions = { enableHighAccuracy: true, timeout: 10000, maximumAge: 60000 }) {
  return new Promise<GeolocationPosition>((resolve, reject) => {
    if (!navigator.geolocation) reject(Object.assign(new Error("unsupported"), { code: 2 }));
    else navigator.geolocation.getCurrentPosition(resolve, reject, options);
  });
}

/** True when the browser already granted location (no prompt will appear). */
export async function locationGranted() {
  try {
    return (await navigator.permissions?.query({ name: "geolocation" as PermissionName }))?.state === "granted";
  } catch {
    return false;
  }
}
