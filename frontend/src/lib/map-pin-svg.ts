/**
 * The place pin's artwork without Leaflet, for surfaces that aren't Leaflet maps (the
 * tile previews). `map-pin.ts` wraps the same markup in a Leaflet divIcon.
 *
 * A teardrop in the accent colour (`currentColor`, so it follows the palette) with a
 * white inner dot and a white outline; vector, so it stays crisp at any device pixel
 * ratio. Its tip is at PLACE_PIN_TIP in a PLACE_PIN_SIZE box.
 */
export const PLACE_PIN_SIZE = { width: 32, height: 44 } as const;
/** The tip, in pixels from the top-left of the pin box: the point that marks the place. */
export const PLACE_PIN_TIP = { x: 16, y: 43 } as const;

/** `saved`: a bookmark in place of the dot, on a larger pin with the colours swapped. */
export function placePinSvg(saved = false) {
  return `<svg class="place-pin-svg" xmlns="http://www.w3.org/2000/svg" width="${PLACE_PIN_SIZE.width}" height="${PLACE_PIN_SIZE.height}" viewBox="0 0 32 44" aria-hidden="true" focusable="false"><path d="M16 43C16 43 3 27.6 3 16a13 13 0 0 1 26 0c0 11.6-13 27-13 27z" fill="${saved ? "#fff" : "currentColor"}" stroke="${saved ? "currentColor" : "#fff"}" stroke-width="2" stroke-linejoin="round"/>${saved ? '<path d="M11 9h10v14.5l-5-3.6-5 3.6z" fill="currentColor"/>' : '<circle cx="16" cy="16" r="5.2" fill="#fff"/>'}</svg>`;
}
