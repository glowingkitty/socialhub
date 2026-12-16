/** Directions links behind "Navigate" (Apple: `MapDestination`). Built only on a tap or render of
 * an item whose address this reader can see. */
export type MapDestination = { name: string; address: string; latitude?: number | null; longitude?: number | null };

function target(place: MapDestination) {
  const { latitude, longitude } = place;
  return typeof latitude === "number" && typeof longitude === "number" ? `${latitude},${longitude}` : place.address || place.name;
}

export function directionsLinks(place: MapDestination) {
  const name = encodeURIComponent(place.name || place.address);
  const to = encodeURIComponent(target(place));
  return {
    apple: `maps://?daddr=${to}&q=${name}`,
    google: `https://www.google.com/maps/dir/?api=1&destination=${to}#${name}`,
  };
}
