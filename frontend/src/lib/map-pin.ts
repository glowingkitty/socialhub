import L from "leaflet";
import { PLACE_PIN_SIZE, PLACE_PIN_TIP, placePinSvg } from "./map-pin-svg";

export { PLACE_PIN_SIZE, PLACE_PIN_TIP, placePinSvg } from "./map-pin-svg";

/**
 * The shared teardrop place pin as a Leaflet icon, anchored at its tip, for every map
 * that marks a place (meeting place picker, profile place maps, events and spaces).
 * Profile photo pins stay round and don't use this. Styling: `.place-pin` (in
 * `map-pin.css`, imported by the maps that use it); `--pin-color` overrides the accent.
 */
export function placePinIcon(options: { className?: string } = {}) {
  return L.divIcon({
    className: ["place-pin", options.className].filter(Boolean).join(" "),
    html: placePinSvg(),
    iconSize: [PLACE_PIN_SIZE.width, PLACE_PIN_SIZE.height],
    iconAnchor: [PLACE_PIN_TIP.x, PLACE_PIN_TIP.y],
  });
}
