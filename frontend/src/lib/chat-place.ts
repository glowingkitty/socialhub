import type { MeetingPlace, Message } from "./types";

export interface ChatPlace {
  name: string;
  category?: string;
  street_address?: string;
  postcode?: string;
  city?: string;
  latitude?: number;
  longitude?: number;
  osm_id?: string;
}

export function chatPlace(selection: MeetingPlace): ChatPlace {
  const { name, category, streetAddress, postcode, city, latitude, longitude, osmId } = selection;
  return { name: name.trim(), category, street_address: streetAddress ?? selection.address, postcode, city, latitude, longitude, osm_id: osmId };
}

function coordinates(place: ChatPlace) {
  const { latitude, longitude } = place;
  if (latitude != null && longitude != null && Math.abs(latitude) <= 90 && Math.abs(longitude) <= 180) {
    return `${latitude},${longitude}`;
  }
}

export function placeText(place: ChatPlace) {
  return coordinates(place) ? `${place.name}\n${streetMapURL(place)}` : place.name;
}

export function messagePlace(message: Message): ChatPlace | undefined {
  if (message.deleted || message.attachment || message.sticker || message.media?.length) return;
  if (message.place?.name) return message.place;
  // The old Share button emitted exactly one name line followed by an OSM marker URL.
  const [name, link, extra] = message.text.trim().split(/\r?\n/);
  if (!name?.trim() || !link || extra !== undefined) return;
  let url: URL;
  try { url = new URL(link.trim()); } catch { return; }
  if (url.protocol !== "https:" || !["openstreetmap.org", "www.openstreetmap.org"].includes(url.host)
    || url.username || url.password || url.pathname !== "/") return;
  const lat = url.searchParams.get("mlat");
  const lon = url.searchParams.get("mlon");
  const decimal = /^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?$/i;
  if (!decimal.test(lat?.trim() ?? "") || !decimal.test(lon?.trim() ?? "")) return;
  const place = { name: name.trim(), latitude: Number(lat), longitude: Number(lon) };
  return coordinates(place) ? place : undefined;
}

function streetMapURL(place: ChatPlace) {
  return coordinates(place)
    ? `https://www.openstreetmap.org/?mlat=${place.latitude}&mlon=${place.longitude}`
    : `https://www.openstreetmap.org/search?query=${encodeURIComponent(place.name)}`;
}

export function mapLinks(place: ChatPlace, apple: boolean) {
  const point = coordinates(place);
  const label = [place.name, place.street_address, place.postcode, place.city].filter(Boolean).join(", ");
  // Keep the search anchored to the pin. The fragment keeps the place name with the link.
  const google = `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(point ?? label)}${point ? `#${encodeURIComponent(place.name)}` : ""}`;
  if (apple) {
    const appleMaps = `https://maps.apple.com/?q=${encodeURIComponent(point ? place.name : label)}${point ? `&ll=${point}` : ""}`;
    return { google, apple: appleMaps };
  }
  return { google, osm: `${streetMapURL(place)}${point ? `#map=18/${place.latitude}/${place.longitude}` : ""}` };
}

export function prefersAppleMaps(platform = navigator.platform, agent = navigator.userAgent) {
  return /Mac|iPhone|iPad|iPod/.test(platform) || /Macintosh|iPhone|iPad|iPod/.test(agent);
}
