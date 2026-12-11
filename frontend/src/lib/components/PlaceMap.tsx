import { useEffect, useRef, useState } from "react";
import L from "leaflet";
import "#lib/leaflet-focus";
import "leaflet/dist/leaflet.css";
import "./PlaceMap.css";
import "#lib/map-pin.css";
import { OSM_ATTRIBUTION, TILE_URL } from "#lib/places";
import { placePinIcon } from "#lib/map-pin";
import { watchMapTheme } from "#lib/map-theme";
import { reducedMotion } from "#lib/motion";
import type { GeoPoint } from "#lib/types";
import { t } from "#lib/i18n";

watchMapTheme();

interface Props {
  /** Where the map opens when there is no pin yet (your position, home city, last place). */
  center: GeoPoint;
  /** The chosen spot (the teardrop pin's tip), if any. */
  pin: GeoPoint | null;
  zoom?: number;
  /** Tap on the map or drag the pin: a new spot. */
  onPick: (point: GeoPoint) => void;
  /** The map's accessible name (the place picker words it per purpose). */
  label?: string;
}

// A failed tile stays empty (the skeleton background shows), never a broken image.
const EMPTY_TILE = "data:image/gif;base64,R0lGODlhAQABAAAAACH5BAEKAAEALAAAAAABAAEAAAICTAEAOw==";
const touchFirst = () => matchMedia("(pointer: coarse)").matches;

/**
 * Real OpenStreetMap map for picking a place: tap to set the pin, drag it to adjust.
 * On touch screens one finger keeps scrolling the form (the map itself doesn't pan;
 * pinch zooms), so the picker never traps the page. A neutral skeleton shows until the
 * first tiles arrive.
 */
export default function PlaceMap({ center, pin, zoom = 16, onPick, label: givenLabel }: Props) {
  const label = givenLabel ?? t("places.metMap");
  const node = useRef<HTMLDivElement>(null);
  const map = useRef<L.Map | null>(null);
  const marker = useRef<L.Marker | null>(null);
  const pick = useRef(onPick);
  pick.current = onPick;
  const [loaded, setLoaded] = useState(false);

  useEffect(() => {
    const motion = !reducedMotion();
    const start = pin ?? center;
    const instance = L.map(node.current!, {
      trackResize: false,
      center: [start.latitude, start.longitude],
      zoom,
      zoomAnimation: motion,
      fadeAnimation: motion,
      markerZoomAnimation: motion,
      scrollWheelZoom: false,
      dragging: !touchFirst(),
      doubleClickZoom: false,
    });
    instance.attributionControl.setPrefix(false);
    L.tileLayer(`${TILE_URL}/{z}/{x}/{y}.png`, {
      maxZoom: 19,
      errorTileUrl: EMPTY_TILE,
      attribution: `<a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener noreferrer">${OSM_ATTRIBUTION}</a>`,
      referrerPolicy: "strict-origin-when-cross-origin",
    } as L.TileLayerOptions)
      .on("tileload", () => setLoaded(true))
      .addTo(instance);
    instance.on("click", (event: L.LeafletMouseEvent) => pick.current({ latitude: event.latlng.lat, longitude: event.latlng.lng }));
    map.current = instance;
    // Tests read the projected point of the pin.
    if (import.meta.env.DEV) (node.current as HTMLDivElement & { __placeMap?: L.Map }).__placeMap = instance;
    const resize = new ResizeObserver(() => instance.invalidateSize({ pan: false }));
    resize.observe(node.current!);
    return () => {
      resize.disconnect();
      instance.remove();
      map.current = null;
      marker.current = null;
    };
  }, []);

  // The pin follows the chosen spot; the map recentres when the spot leaves the view.
  useEffect(() => {
    const instance = map.current;
    if (!instance) return;
    if (!pin) {
      marker.current?.remove();
      marker.current = null;
      instance.setView([center.latitude, center.longitude], instance.getZoom(), { animate: false });
      return;
    }
    const at = L.latLng(pin.latitude, pin.longitude);
    if (!marker.current) {
      marker.current = L.marker(at, { icon: placePinIcon(), draggable: true, keyboard: false, autoPan: true })
        .on("dragend", (event) => {
          const point = (event.target as L.Marker).getLatLng();
          pick.current({ latitude: point.lat, longitude: point.lng });
        })
        .addTo(instance);
      marker.current.getElement()?.setAttribute("aria-hidden", "true");
    } else marker.current.setLatLng(at);
    if (!instance.getBounds().pad(-0.15).contains(at)) instance.setView(at, instance.getZoom(), { animate: !reducedMotion() });
  }, [pin?.latitude, pin?.longitude, center.latitude, center.longitude]);

  return (
    <div className="place-map" data-loaded={loaded || undefined}>
      <div ref={node} className="place-map-canvas" role="group" aria-label={label} />
    </div>
  );
}
