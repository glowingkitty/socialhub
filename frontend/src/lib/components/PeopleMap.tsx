import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import L from "leaflet";
import "leaflet/dist/leaflet.css";
import Supercluster, { type ClusterProperties } from "supercluster";
import "./PeopleMap.css";
import { OSM_ATTRIBUTION, TILE_URL, distanceMetres } from "#lib/places";
import { initialPins, visitLabel, type MapPin, type VisitorGroup } from "#lib/people-map";
import { reducedMotion } from "#lib/motion";
import type { GeoPoint } from "#lib/types";
import type { MapView } from "#lib/map-area";
import { watchMapTheme } from "#lib/map-theme";
import { applyMapMode, attachMapMode, type MapGestures } from "#lib/map-mode";

watchMapTheme();

interface Props {
  pins: MapPin[];
  /** The current city: the map starts there and fits the people around it. */
  center?: GeoPoint;
  onOpen: (id: string) => void;
  /** Called after every move/zoom (the title follows the visible area). */
  onViewChange?: (view: MapView) => void;
  /** Region name and what a cluster counts ("people", "posts"). */
  label?: string;
  noun?: string;
  /** Pins at the very same spot (e.g. several posts at a city centre) never split: open them together. */
  onOpenMany?: (ids: string[]) => void;
  /**
   * People visiting a city (city level only): one translucent radius circle per city with
   * their photos; a tap lists them ("Visiting Berlin now") instead of zooming.
   */
  visitors?: VisitorGroup[];
  /**
   * Same modes as the Events/Spaces map (map-mode.ts): "cooperative" for the mini map at
   * the top of the list (a tap calls onTap, which expands it), "full" for the expanded map.
   */
  gestures?: MapGestures;
  onTap?: () => void;
}

const escape = (text: string) => text.replace(/[&<>"']/g, (char) => `&#${char.charCodeAt(0)};`);
type PinProps = { pin: MapPin };
// Status badges (bottom right): a house for a home address, a suitcase for a visit.
const HOUSE = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3.5 11.2 12 4l8.5 7.2V20h-6v-5.2h-5V20h-6z"/></svg>`;
const SUITCASE = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 7V5.6C9 4.7 9.7 4 10.6 4h2.8c.9 0 1.6.7 1.6 1.6V7h3.5c1 0 1.9.9 1.9 1.9v9.2c0 1-.9 1.9-1.9 1.9H5.5c-1 0-1.9-.9-1.9-1.9V8.9C3.6 7.9 4.5 7 5.5 7zm1.8 0h2.4V5.8h-2.4z"/></svg>`;
const badge = (kind: "home" | "travel") =>
  `<span class="people-map-badge ${kind}" data-badge="${kind}">${kind === "home" ? HOUSE : SUITCASE}</span>`;
// A visitor circle covers the city, never a spot inside it.
const CITY_RADIUS_METRES = 4500;
// "In the current city" for the first view (Potsdam, 27 km from Berlin, joins on zoom-out).
const CITY_FOCUS_METRES = 20000;

/**
 * People on an OpenStreetMap map (Leaflet + supercluster). Round photo pins; nearby
 * pins merge into a numbered cluster when zoomed out. Tiles come from the public OSM
 * tile server (prototype only: tile requests reveal the viewed area to that server).
 */
export default function PeopleMap({ pins, center, onOpen, onViewChange, label = "Map of people", noun = "people", onOpenMany, visitors = [], gestures = "full", onTap }: Props) {
  const mode = useRef({ gestures, onTap });
  mode.current = { gestures, onTap };
  const zoomControl = useRef<L.Control.Zoom | null>(null);
  const stopMode = useRef(() => {});
  const [hint, setHint] = useState(false);
  const node = useRef<HTMLDivElement>(null);
  const visitorLayer = useRef<L.LayerGroup | null>(null);
  // The visitors list ("Visiting Berlin now") and the marker to return focus to.
  const [sheet, setSheet] = useState<VisitorGroup | null>(null);
  const sheetOpener = useRef<HTMLElement | null>(null);
  const sheetTitle = useId();
  const map = useRef<L.Map | null>(null);
  const layer = useRef<L.LayerGroup | null>(null);
  const index = useRef<Supercluster<PinProps> | null>(null);
  const open = useRef(onOpen);
  open.current = onOpen;
  const viewChanged = useRef(onViewChange);
  viewChanged.current = onViewChange;
  const openMany = useRef(onOpenMany);
  openMany.current = onOpenMany;
  const nounRef = useRef(noun);
  nounRef.current = noun;
  // null: never fitted yet (an empty set of pins still needs its first view).
  const fitted = useRef<string | null>(null);
  const fit = useRef(() => {});
  // Visitor cities around the current city join the first view.
  const visitorsRef = useRef(visitors);
  visitorsRef.current = visitors;
  // Rebuild clusters only when the pins themselves change, not on every parent render.
  const pinKey = JSON.stringify(pins.map((pin) => [pin.id, pin.latitude, pin.longitude, pin.avatar]));

  useEffect(() => {
    const element = node.current!;
    const instance = L.map(element, {
      zoomControl: false,
      attributionControl: true,
      zoomAnimation: !reducedMotion(),
      fadeAnimation: !reducedMotion(),
      markerZoomAnimation: !reducedMotion(),
      worldCopyJump: true,
      // A centre and zoom from the start: nothing may read the view before it exists
      // (Leaflet throws "Set map center and zoom first"), e.g. with zero pins.
      center: center ? [center.latitude, center.longitude] : [52.52, 13.405],
      zoom: 11,
    });
    instance.attributionControl.setPrefix('<a href="https://leafletjs.com" target="_blank" rel="noopener noreferrer">Leaflet</a>');
    L.tileLayer(`${TILE_URL}/{z}/{x}/{y}.png`, {
      maxZoom: 19,
      attribution: `<a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener noreferrer">${OSM_ATTRIBUTION}</a>`,
      referrerPolicy: "strict-origin-when-cross-origin",
    } as L.TileLayerOptions).addTo(instance);
    layer.current = L.layerGroup().addTo(instance);
    visitorLayer.current = L.layerGroup().addTo(instance);
    map.current = instance;
    instance.on("moveend", () => {
      render();
      const bounds = instance.getBounds();
      const middle = instance.getCenter();
      viewChanged.current?.({
        center: { latitude: middle.lat, longitude: middle.lng },
        zoom: instance.getZoom(),
        bounds: [bounds.getSouth(), bounds.getWest(), bounds.getNorth(), bounds.getEast()],
      });
    });
    // Taps expand the mini map, cooperative touch, and size changes (mini ↔ full, a panel
    // opening beside it) keep the view and its tiles (map-mode.ts).
    // The current mode from the start (the effect below only runs on later changes).
    stopMode.current = applyMapMode(instance, element, mode.current.gestures, zoomControl);
    const detach = attachMapMode(instance, element, () => ({
      gestures: mode.current.gestures,
      onTap: mode.current.onTap,
      onHint: setHint,
      onResize: () => {
        fit.current();
        render();
      },
    }));
    return () => {
      stopMode.current();
      detach();
      instance.remove();
      map.current = null;
    };
  }, []);

  function render() {
    const instance = map.current;
    const clusters = index.current;
    if (!instance || !clusters || !layer.current) return;
    const bounds = instance.getBounds();
    const zoom = Math.round(instance.getZoom());
    const features = clusters.getClusters([bounds.getWest() - 1, bounds.getSouth() - 1, bounds.getEast() + 1, bounds.getNorth() + 1], zoom);
    layer.current.clearLayers();
    for (const feature of features) {
      const [longitude, latitude] = feature.geometry.coordinates;
      const props = feature.properties as Partial<ClusterProperties> & Partial<PinProps>;
      if (props.cluster) {
        const leaves = clusters.getLeaves(props.cluster_id!, 3).map((leaf) => leaf.properties.pin);
        const count = props.point_count!;
        // Count at the bottom left; the status badge keeps the bottom right.
        const home = leaves.some((pin) => pin.badge === "home");
        const marker = L.marker([latitude, longitude], {
          icon: L.divIcon({
            className: "people-map-marker",
            iconSize: [56, 56],
            iconAnchor: [28, 28],
            html: `<span class="people-map-cluster">${leaves.map((pin) => `<img src="${escape(pin.avatar)}" alt="">`).join("")}<b class="people-map-count">${count}</b>${home ? badge("home") : ""}<span class="sr-only">${count} ${nounRef.current} here. Zoom in</span></span>`,
          }),
          keyboard: true,
          riseOnHover: true,
        });
        marker.on("click", () => {
          const expansion = clusters.getClusterExpansionZoom(props.cluster_id!);
          if (expansion > 17 && openMany.current) {
            openMany.current(clusters.getLeaves(props.cluster_id!, Infinity).map((leaf) => leaf.properties.pin.id));
            return;
          }
          const target = Math.min(expansion, 18);
          instance.flyTo([latitude, longitude], target, { duration: reducedMotion() ? 0 : 0.4 });
        });
        layer.current.addLayer(marker);
      } else if (props.pin) {
        const pin = props.pin;
        const marker = L.marker([latitude, longitude], {
          icon: L.divIcon({
            className: "people-map-marker",
            iconSize: [48, 48],
            iconAnchor: [24, 24],
            html: `<span class="people-map-avatar"><span class="people-map-pin ${pin.source}" title="${escape(pin.name)}"><img src="${escape(pin.avatar)}" alt=""></span>${pin.badge ? badge(pin.badge) : ""}<span class="sr-only">${escape(pin.name)}</span></span>`,
          }),
          keyboard: true,
          riseOnHover: true,
        });
        marker.on("click", () => open.current(pin.id));
        layer.current.addLayer(marker);
      }
    }
  }

  useEffect(() => {
    const instance = map.current;
    if (!instance) return;
    const clusters = new Supercluster<PinProps>({ radius: 60, extent: 256, maxZoom: 17 });
    clusters.load(pins.map((pin) => ({ type: "Feature", geometry: { type: "Point", coordinates: [pin.longitude, pin.latitude] }, properties: { pin } })));
    index.current = clusters;
    // Fit once per set of people (first view, or after the filters change it), not on every update.
    const key = pins.map((pin) => pin.id).sort().join("|");
    fit.current = () => {
      const size = instance.getSize();
      // A hidden or zero-size map cannot fit yet: try again once it has a size.
      if (!size.x || !size.y || key === fitted.current) return;
      fitted.current = key;
      const nearbyVisits = visitorsRef.current.map((group) => ({ id: group.city, latitude: group.latitude, longitude: group.longitude }));
      const around = [...initialPins(pins, center), ...(center ? nearbyVisits.filter((point) => distanceMetres(center, point) <= 80000) : [])];
      // The first view is the current city itself (the mini map is small; expanding keeps
      // the zoom): pins within the city first, the wider area only if the city has none.
      const local = center ? around.filter((point) => distanceMetres(center, point) <= CITY_FOCUS_METRES) : [];
      const focus = local.length > 1 ? local : around;
      // Clear the floating top bar (and on the full map the title and the tab bar).
      const full = mode.current.gestures === "full";
      if (focus.length > 1)
        instance.fitBounds(L.latLngBounds(focus.map((pin) => [pin.latitude, pin.longitude])), {
          // Never more padding than the map can spare (a small preview map).
          paddingTopLeft: [Math.min(full ? 64 : 40, size.x * 0.2), Math.min(full ? 160 : 84, size.y * 0.3)],
          paddingBottomRight: [Math.min(full ? 64 : 40, size.x * 0.2), Math.min(full ? 170 : 30, size.y * 0.3)],
          // City scale at most: expanding keeps the zoom, so the full map still shows the city.
          maxZoom: full ? 14 : 12,
          animate: false,
        });
      else if (focus.length === 1) instance.setView([focus[0].latitude, focus[0].longitude], 14, { animate: false });
      else instance.setView(center ? [center.latitude, center.longitude] : [52.52, 13.405], 11, { animate: false });
    };
    fit.current();
    render();
  }, [pinKey, center?.latitude, center?.longitude]);

  // Visitors: one radius circle per city with stacked photos (up to 3, then "+N"), the
  // count at the bottom left and the travel badge at the bottom right. No clustering and
  // no zoom: a tap opens the list.
  const visitorKey = JSON.stringify(visitors.map((group) => [group.city, group.latitude, group.longitude, group.visitors.map((visitor) => visitor.id)]));
  useEffect(() => {
    const group = visitorLayer.current;
    if (!group) return;
    group.clearLayers();
    for (const city of visitors) {
      const shown = city.visitors.slice(0, 3);
      const more = city.visitors.length - shown.length;
      const count = city.visitors.length;
      const width = 8 + 34 + (shown.length - 1) * 20 + (more > 0 ? 20 + Math.max(0, String(more).length - 1) * 7 : 0);
      const name =
        count === 1 ? `${city.visitors[0].name} is visiting ${city.city}. Show who` : `${count} people visiting ${city.city}. Show who`;
      const show = (event: L.LeafletEvent) => {
        L.DomEvent.stopPropagation(event as L.LeafletMouseEvent);
        sheetOpener.current = marker.getElement() ?? null;
        setSheet(city);
      };
      const circle = L.circle([city.latitude, city.longitude], {
        radius: CITY_RADIUS_METRES,
        className: "people-map-visit-radius",
        interactive: true,
        bubblingMouseEvents: false,
      });
      circle.on("click", show);
      // The photo stack sits at the city centre, beneath people pins and clusters (those
      // stay tappable on top); the translucent circle around it opens the list too.
      const marker = L.marker([city.latitude, city.longitude], {
        icon: L.divIcon({
          className: "people-map-marker people-map-visit-marker",
          // Centred on the city: the box is as wide as the stack (photos overlap by 14px,
          // "+N" by 10px; 4px padding each side).
          iconSize: [width, 42],
          iconAnchor: [width / 2, 21],
          html: `<span class="people-map-visit${count > 1 ? " many" : ""}" data-count="${count}"><span class="people-map-stack">${shown
            .map((visitor) => `<img src="${escape(visitor.avatar)}" alt="">`)
            .join("")}${more > 0 ? `<i class="people-map-more">+${more}</i>` : ""}</span>${count > 1 ? `<b class="people-map-count">${count}</b>` : ""}${badge("travel")}</span>`,
        }),
        keyboard: true,
        riseOnHover: true,
        zIndexOffset: -500,
      });
      marker.on("click", show);
      marker.on("add", () => marker.getElement()?.setAttribute("aria-label", name));
      group.addLayer(circle);
      group.addLayer(marker);
    }
  }, [visitorKey]);

  // Mini ↔ full: the same instance only switches handlers and the +/- control.
  useLayoutEffect(() => {
    const instance = map.current;
    if (!instance) return;
    stopMode.current();
    stopMode.current = applyMapMode(instance, node.current!, gestures, zoomControl);
  }, [gestures]);

  // The list: Escape or Close shuts it and focus goes back to the circle's marker.
  const sheetNode = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!sheet) return;
    sheetNode.current?.querySelector<HTMLElement>("h2")?.focus();
    const key = (event: KeyboardEvent) => {
      if (event.key === "Escape") closeSheet();
    };
    addEventListener("keydown", key);
    return () => removeEventListener("keydown", key);
  }, [sheet]);
  function closeSheet() {
    setSheet(null);
    sheetOpener.current?.focus();
  }

  // Leaflet owns the canvas element; the list sheet is React's, on top of it.
  return (
    <div className="people-map" role="region" aria-label={label} data-gestures={gestures} data-component="PeopleMap">
      <div ref={node} className="people-map-canvas" />
      <p className="map-mode-hint" data-shown={hint || undefined} aria-hidden="true">
        Use two fingers to move the map
      </p>
      {sheet ? (
        <div ref={sheetNode} className="people-map-sheet" role="dialog" aria-labelledby={sheetTitle} data-component="PeopleMap">
          <header className="people-map-sheet-head">
            <h2 id={sheetTitle} tabIndex={-1}>
              Visiting {sheet.city} now
            </h2>
            <button type="button" className="people-map-sheet-close" aria-label="Close" onClick={closeSheet}>
              <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round">
                <path d="M6 6l12 12M18 6 6 18" />
              </svg>
            </button>
          </header>
          <ul>
            {sheet.visitors.map((visitor) => (
              <li key={visitor.id}>
                <button
                  type="button"
                  onClick={() => {
                    setSheet(null);
                    open.current(visitor.id);
                  }}
                >
                  <span className="people-map-sheet-avatar">
                    <img src={visitor.avatar} alt="" />
                    <span className="people-map-badge travel" dangerouslySetInnerHTML={{ __html: SUITCASE }} />
                  </span>
                  <span className="people-map-sheet-text">
                    <strong>{visitor.name}</strong>
                    <small>{visitLabel(sheet.city, visitor.until)}</small>
                  </span>
                </button>
              </li>
            ))}
          </ul>
        </div>
      ) : null}
    </div>
  );
}
