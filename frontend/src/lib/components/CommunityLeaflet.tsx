import { useEffect, useLayoutEffect, useRef, useState } from "react";
import L from "leaflet";
import "#lib/leaflet-focus";
import "leaflet/dist/leaflet.css";
import Supercluster, { type ClusterProperties } from "supercluster";
import "./CommunityLeaflet.css";
import { OSM_ATTRIBUTION, TILE_URL, distanceMetres } from "#lib/places";
import { gatheringPoint } from "#lib/gathering-geo";
import { PLACE_PIN_TIP, placePinSvg } from "#lib/map-pin-svg";
import "#lib/map-pin.css";
import { reducedMotion } from "#lib/motion";
import { watchMapTheme } from "#lib/map-theme";
import { t } from "#lib/i18n";
import { applyMapMode, attachMapMode, type MapGestures } from "#lib/map-mode";
import type { EventItem, GeoPoint, SpaceItem } from "#lib/types";
import { REFINED } from "#lib/refined";
import { LUCIDE, type LucideName } from "#lib/design/generated/lucide";

watchMapTheme();

export type { MapGestures };

const isSaved = (item: object) => "saved" in item && !!item.saved;
interface Props {
  kind: "event" | "space";
  items: (EventItem | SpaceItem)[];
  selectedId?: string;
  onSelect: (id: string) => void;
  onOpenCluster?: (items: Item[]) => void;
  gestures?: MapGestures;
  onTap?: () => void;
  /** Full-screen overview: controls sit clear of the floating top bar and the tab bar. */
  fullscreen?: boolean;
  /** The current city: the view fits the places around it (else all of them). */
  center?: GeoPoint;
}
// "Around the current city" for the first view (like the People map's initialPins, but
// city scale: Potsdam or Leipzig join as you zoom out, grouped into count bubbles).
const NEAR_METRES = 25000;

const escape = (text: string) => text.replace(/[&<>"']/g, (char) => `&#${char.charCodeAt(0)};`);
// A failed tile shows as empty instead of a broken image.
const EMPTY_TILE = "data:image/gif;base64,R0lGODlhAQABAAAAACH5BAEKAAEALAAAAAABAAEAAAICTAEAOw==";
type Item = EventItem | SpaceItem;
const MAX_MAP_ZOOM = 19;
type PinProps = { item: Item };

/** Lucide's own shapes as markup, for Leaflet's icons. */
const lucideSvg = (name: LucideName, size: number, fill = "none") => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="${size}" height="${size}" fill="${fill}" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${LUCIDE[name].map(([tag, attributes]) => `<${tag} ${Object.entries(attributes).map(([key, value]) => `${key}="${value}"`).join(" ")}/>`).join("")}</svg>`;
/** The refined design's pin: a pill with the place's name, or only the pin where the page already names it. */
function refinedPin(item: Item, alone: boolean): L.DivIconOptions {
  const saved = isSaved(item);
  return {
    className: "community-marker",
    iconSize: null as unknown as L.PointExpression,
    // The tip of the pin inside the pill marks the place.
    iconAnchor: alone ? [17, 31] : [18, 27],
    html: alone ? `<span class="community-pin alone">${lucideSvg("map-pin", 34, "var(--accent-soft)")}</span>`
      : `<span class="community-pin pill${saved ? " saved" : ""}">${lucideSvg(saved ? "bookmark" : "map-pin", 17, saved ? "currentColor" : "none")}<span class="community-pin-label">${escape(item.title)}</span></span>`,
  };
}

/**
 * OpenStreetMap (Leaflet) map of events or spaces with labelled markers; nearby places
 * merge into a count bubble when zoomed out (supercluster, like the People map) that
 * splits on zoom or tap.
 */
export default function CommunityLeaflet({ kind, items, selectedId = "", onSelect, onOpenCluster, gestures = "none", onTap, fullscreen = false, center }: Props) {
  const node = useRef<HTMLDivElement>(null);
  const map = useRef<L.Map | null>(null);
  const layer = useRef<L.LayerGroup | null>(null);
  const handlers = useRef({ onSelect, onOpenCluster, onTap, gestures, fullscreen, kind, selectedId });
  handlers.current = { onSelect, onOpenCluster, onTap, gestures, fullscreen, kind, selectedId };
  const zoomControl = useRef<L.Control.Zoom | null>(null);
  const stopMode = useRef(() => {});
  const fit = useRef(() => {});
  const fittedKey = useRef<string | null>(null);
  const render = useRef(() => {});
  // Keep the selected place in view (e.g. the map narrowing to the left column when its
  // detail panel opens beside it).
  const reveal = useRef((_animate: boolean) => {});
  const [hint, setHint] = useState(false);

  useEffect(() => {
    const motion = !reducedMotion();
    const element = node.current!;
    const instance = L.map(element, {
      trackResize: false,
      zoomControl: false,
      zoomAnimation: motion,
      fadeAnimation: motion,
      markerZoomAnimation: motion,
      // Always a centre and zoom before anything reads the view (fitted to the places below).
      center: [52.505, 13.44],
      zoom: 13,
    });
    instance.attributionControl.setPrefix(false);
    L.tileLayer(`${TILE_URL}/{z}/{x}/{y}.png`, {
      maxZoom: MAX_MAP_ZOOM,
      errorTileUrl: EMPTY_TILE,
      attribution: `<a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener noreferrer">${OSM_ATTRIBUTION}</a>`,
      referrerPolicy: "strict-origin-when-cross-origin",
    } as L.TileLayerOptions).addTo(instance);
    layer.current = L.layerGroup().addTo(instance);
    instance.on("moveend", () => render.current());
    map.current = instance;
    // The current mode from the start (the effect below only runs on later changes).
    stopMode.current = applyMapMode(instance, element, handlers.current.gestures, zoomControl);
    instance.attributionControl.setPosition("bottomright");
    // Taps expand, cooperative touch, size changes keep the places in place (map-mode.ts).
    const detach = attachMapMode(instance, element, () => ({
      gestures: handlers.current.gestures,
      onTap: handlers.current.onTap,
      onHint: setHint,
      onResize: () => {
        fit.current();
        render.current();
        reveal.current(false);
      },
    }));
    return () => {
      stopMode.current();
      detach();
      instance.remove();
      map.current = null;
    };
  }, []);

  // One map instance: switching between the mini and the full-screen map only toggles its
  // handlers and controls, so expanding never reloads tiles.
  useLayoutEffect(() => {
    const instance = map.current;
    if (!instance) return;
    stopMode.current();
    stopMode.current = applyMapMode(instance, node.current!, gestures, zoomControl);
    instance.attributionControl.setPosition("bottomright");
  }, [gestures, fullscreen]);

  const key = items.map((item) => item.id).join("|");
  const savedKey = items.filter(isSaved).map((item) => item.id).join("|");
  useEffect(() => {
    const instance = map.current;
    if (!instance || !layer.current) return;
    const points = items.map((item) => ({ item, point: gatheringPoint(item) }));
    const clusters = new Supercluster<PinProps>({ radius: 32, extent: 256, maxZoom: MAX_MAP_ZOOM });
    clusters.load(
      // Saved spaces are never folded into a cluster: their pin stays on the map.
      points
        .filter(({ item }) => !isSaved(item))
        .map(({ item, point }) => ({ type: "Feature", geometry: { type: "Point", coordinates: [point.longitude, point.latitude] }, properties: { item } })),
    );
    // An event whose address only attendees see: a circle around its randomly offset centre
    // (docs/specs/events-projects.md "Address and sign-ups"), drawn under its pin.
    const circle = (item: Item) => {
      const area = "area" in item ? item.area : undefined;
      return area ? L.circle([area.latitude, area.longitude], { radius: area.radiusM, className: "event-area-circle", interactive: false }) : null;
    };
    const marker = (item: Item, latitude: number, longitude: number) => {
      const selected = item.id === handlers.current.selectedId;
      const saved = isSaved(item);
      const pin = L.marker([latitude, longitude], {
        icon: L.divIcon(REFINED ? refinedPin(item, handlers.current.gestures === "none") : {
          className: "community-marker",
          iconSize: null as unknown as L.PointExpression,
          // The shared teardrop place pin, anchored at its tip; the name sits beside its head.
          iconAnchor: [PLACE_PIN_TIP.x, PLACE_PIN_TIP.y],
          html: `<span class="community-pin${selected ? " selected" : ""}${saved ? " saved" : ""}" data-kind="${kind}"><span class="place-pin">${placePinSvg(saved)}</span><span class="community-pin-label">${escape(item.title)}</span></span>`,
        }),
        keyboard: true,
        zIndexOffset: selected ? 1000 : saved ? 500 : 0,
      });
      pin.on("click", () => handlers.current.onSelect(item.id));
      pin.on("add", () => {
        const element = pin.getElement();
        if (REFINED && selected) element?.classList.add("selected");
        element?.setAttribute("aria-label", t(kind === "event" ? "places.viewOnEventsMap" : "places.viewOnSpacesMap", { title: item.title }));
        element?.setAttribute("aria-pressed", String(selected));
      });
      return pin;
    };
    render.current = () => {
      const group = layer.current;
      if (!group || !map.current) return;
      const size = instance.getSize();
      if (!size.x || !size.y) return;
      const bounds = instance.getBounds();
      const zoom = Math.round(instance.getZoom());
      group.clearLayers();
      for (const { item } of points) {
        const area = circle(item);
        if (area) group.addLayer(area);
      }
      for (const { item, point } of points) {
        if (isSaved(item)) group.addLayer(marker(item, point.latitude, point.longitude));
      }
      for (const feature of clusters.getClusters([bounds.getWest() - 1, bounds.getSouth() - 1, bounds.getEast() + 1, bounds.getNorth() + 1], zoom)) {
        const [longitude, latitude] = feature.geometry.coordinates;
        const props = feature.properties as Partial<ClusterProperties> & Partial<PinProps>;
        if (!props.cluster) {
          if (props.item) group.addLayer(marker(props.item, latitude, longitude));
          continue;
        }
        const count = props.point_count!;
        const clusterId = props.cluster_id!;
        const expansion = clusters.getClusterExpansionZoom(clusterId);
        const terminal = expansion > MAX_MAP_ZOOM;
        const label = kind === "event"
          ? terminal ? "places.clusterEventsTitle" : "places.clusterEvents"
          : terminal ? "places.clusterSpacesTitle" : "places.clusterSpaces";
        const bubble = L.marker([latitude, longitude], {
          icon: L.divIcon(terminal && zoom >= MAX_MAP_ZOOM ? {
            className: "community-marker community-stacked-pin",
            iconSize: [36, 44],
            iconAnchor: [PLACE_PIN_TIP.x, PLACE_PIN_TIP.y],
            html: `<span class="place-pin">${placePinSvg()}</span><b class="community-stack-count" aria-hidden="true">${count}</b>`,
          } : {
            className: "community-marker community-bubble",
            iconSize: [44, 44],
            iconAnchor: [22, 22],
            html: `<span class="community-cluster"><b aria-hidden="true">${count}</b></span>`,
          }),
          keyboard: true,
          // Above the unclustered saved pins, so their pin never swallows a bubble's tap.
          zIndexOffset: 800,
          riseOnHover: true,
        });
        bubble.on("add", () => bubble.getElement()?.setAttribute("aria-label", t(label, { count })));
        bubble.on("click", () => {
          if (terminal) {
            handlers.current.onOpenCluster?.(clusters.getLeaves(clusterId, count).map(leaf => leaf.properties.item));
          } else {
            instance.flyTo([latitude, longitude], expansion, { animate: !reducedMotion(), duration: 0.4 });
          }
        });
        group.addLayer(bubble);
      }
    };
    // Fit the places once per set of places (and once the map has a size); selecting a
    // place or resizing keeps the view. A later refit animates the zoom, so the old tiles
    // stay until the new ones are in (no empty frame).
    fit.current = () => {
      if (fittedKey.current === key) return;
      const size = instance.getSize();
      if (!size.x || !size.y) return;
      const animate = fittedKey.current !== null && !reducedMotion();
      fittedKey.current = key;
      const { fullscreen, gestures } = handlers.current;
      const near = center ? points.filter(({ point }) => distanceMetres(center, point) <= NEAR_METRES) : points;
      const focus = near.length ? near : points;
      const first = focus[0]?.point;
      const coLocated = focus.length > 1 && first && focus.every(({ point }) =>
        point.latitude === first.latitude && point.longitude === first.longitude);
      if (coLocated) {
        instance.setView([first.latitude, first.longitude], 16, { animate });
      } else if (focus.length > 1)
        instance.fitBounds(L.latLngBounds(focus.map(({ point }) => [point.latitude, point.longitude])), {
          // Clear the floating top bar above; full screen also clears the tab bar below.
          paddingTopLeft: [gestures === "none" ? 30 : 60, fullscreen ? 150 : gestures === "none" ? 40 : 84],
          paddingBottomRight: [130, fullscreen ? 170 : 30],
          maxZoom: 16,
          animate,
        });
      else if (focus.length === 1 && "area" in focus[0].item && focus[0].item.area) {
        // The whole circle in view.
        const { latitude, longitude, radiusM } = focus[0].item.area;
        instance.fitBounds(L.latLng(latitude, longitude).toBounds(radiusM * 2.4), { animate, maxZoom: 16 });
      } else if (focus.length === 1) instance.setView([focus[0].point.latitude, focus[0].point.longitude], 15, { animate });
      else instance.setView([52.505, 13.44], 13, { animate });
    };
    reveal.current = (animate) => {
      const selected = points.find(({ item }) => item.id === handlers.current.selectedId);
      const size = instance.getSize();
      if (!selected || !size.x || !size.y) return;
      const target = L.latLng(selected.point.latitude, selected.point.longitude);
      // Inside the view, clear of the floating top bar and the edges: leave it.
      const point = instance.latLngToContainerPoint(target);
      if (point.x > 40 && point.x < size.x - 40 && point.y > 100 && point.y < size.y - 120) return;
      instance.panTo(target, { animate: animate && !reducedMotion(), duration: 0.35 });
    };
    fit.current();
    render.current();
    reveal.current(true);
  }, [key, savedKey, selectedId, kind, center?.latitude, center?.longitude]);

  // Leaflet owns the inner element's classes; React only styles the outer one.
  return (
    <div className={["community-leaflet", gestures, fullscreen ? "fullscreen" : ""].filter(Boolean).join(" ")} data-gestures={gestures}>
      <div ref={node} className="community-leaflet-map" />
      <p className="map-mode-hint community-leaflet-hint" data-shown={hint || undefined} aria-hidden="true">
        {t("places.twoFingers")}
      </p>
    </div>
  );
}
