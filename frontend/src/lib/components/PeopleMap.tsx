import { formatPostTime, usePostClock } from "#lib/post-time";
import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { meetingDetail } from "#lib/meeting-date";
import L from "leaflet";
import "#lib/leaflet-focus";
import "leaflet/dist/leaflet.css";
import Supercluster, { type ClusterProperties } from "supercluster";
import "./PeopleMap.css";
import { OSM_ATTRIBUTION, TILE_URL } from "#lib/places";
import { initialPins, type MapPin } from "#lib/people-map";
import { avatarSrc } from "#lib/media";
import { reducedMotion } from "#lib/motion";
import type { GeoPoint } from "#lib/types";
import { watchMapTheme } from "#lib/map-theme";
import { applyMapMode, attachMapMode, type MapGestures } from "#lib/map-mode";
import { t } from "#lib/i18n";

interface Props {
  pins: MapPin[];
  /** For a map that is first shown on demand and then retained between opens. */
  active?: boolean;
  /** The current city: the map starts there and fits the people around it. */
  center?: GeoPoint;
  onOpen: (id: string) => void;
  /** Region name and what a cluster counts (people or posts). */
  label?: string;
  noun?: "people" | "posts";
  /** Pins at the very same spot (e.g. several posts at a city centre) never split: open them together. */
  onOpenMany?: (ids: string[]) => void;
  /**
   * Same modes as the Events/Spaces map (map-mode.ts): "cooperative" for the mini map at
   * the top of the list (a tap calls onTap, which expands it), "full" for the expanded map.
   */
  gestures?: MapGestures;
  onTap?: () => void;
  /** Centre on this spot, close up (a tapped post place); `stamp` repeats it for a new tap. */
  focus?: { latitude: number; longitude: number; stamp: number } | null;
  /** Shown over the map (the People legend with its pin filters). */
  children?: ReactNode;
}

const escape = (text: string) => text.replace(/[&<>"']/g, (char) => `&#${char.charCodeAt(0)};`);
const validPoint = ({ latitude, longitude }: GeoPoint) => Math.abs(latitude) <= 90 && Math.abs(longitude) <= 180;
type PinProps = { pin: MapPin };
type ClusterKinds = { home: number; met: number; current: number };
// Badges (bottom right): a house for a home address, two hands meeting for where you met.
export const HOUSE_ICON = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3.5 11.2 12 4l8.5 7.2V20h-6v-5.2h-5V20h-6z"/></svg>`;
export const HANDSHAKE_ICON = `<svg viewBox="0 0 24 24" aria-hidden="true" class="stroke"><path d="M1.5 10.5 6 7"/><path d="M22.5 10.5 18 7"/><path d="M6 7v6l5.2 4.6a1.2 1.2 0 0 0 1.6 0L18 13V7"/><path d="m8.6 10.6 3.6-2.8a1.6 1.6 0 0 1 2 0L18 10.8"/><path d="m9.5 14.2 1.6 1.4M12 12.6l2 1.7"/></svg>`;
export const CURRENT_LOCATION_ICON = '<svg class="stroke" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="7"/><circle cx="12" cy="12" r="2"/><path d="M12 2v3m0 14v3M2 12h3m14 0h3"/></svg>';
export const PIN_ICONS = { home: HOUSE_ICON, current: CURRENT_LOCATION_ICON, met: HANDSHAKE_ICON };
const badge = (kind: keyof typeof PIN_ICONS, corner = "") =>
  `<span class="people-map-badge ${kind}${corner ? ` ${corner}` : ""}" data-badge="${kind}">${PIN_ICONS[kind]}</span>`;

/**
 * People on an OpenStreetMap map (Leaflet + supercluster). Round photo pins; nearby
 * pins merge into a numbered cluster when zoomed out. Tiles come from the public OSM
 * tile server (prototype only: tile requests reveal the viewed area to that server).
 */
export default function PeopleMap({ pins, active = true, center, onOpen, label, noun = "people", onOpenMany, gestures = "full", onTap, focus, children }: Props) {
  const focusRef = useRef(focus);
  focusRef.current = focus;
  // The focus stamp already shown (a refit for new pins must not undo a later pan).
  const focused = useRef(0);
  const now = usePostClock();
  const nowRef = useRef(now);
  nowRef.current = now;
  const mode = useRef({ gestures, onTap });
  mode.current = { gestures, onTap };
  const zoomControl = useRef<L.Control.Zoom | null>(null);
  const stopMode = useRef(() => {});
  const [hint, setHint] = useState(false);
  const node = useRef<HTMLDivElement>(null);
  const map = useRef<L.Map | null>(null);
  const [measured, setMeasured] = useState(false);
  const layer = useRef<L.LayerGroup | null>(null);
  const index = useRef<Supercluster<PinProps, ClusterKinds> | null>(null);
  // Highlighted pins (a tapped post place) never join a cluster: they are drawn on their own.
  const standalone = useRef<MapPin[]>([]);
  const open = useRef(onOpen);
  open.current = onOpen;
  const openMany = useRef(onOpenMany);
  openMany.current = onOpenMany;
  const nounRef = useRef(noun);
  nounRef.current = noun;
  // null: never fitted yet (an empty set of pins still needs its first view).
  const fitted = useRef<string | null>(null);
  const fit = useRef(() => {});
  // Rebuild clusters only when the pins themselves change, not on every parent render.
  const pinKey = JSON.stringify(pins.map((pin) => [pin.id, pin.name, pin.latitude, pin.longitude, pin.avatar, pin.created, pin.latest, pin.highlight, pin.met?.name, pin.met?.date, pin.badge, pin.place]));

  useLayoutEffect(() => {
    const element = node.current;
    if (!active || measured || !element) return;
    const measure = () => {
      if (!element.clientWidth || !element.clientHeight) return;
      observer.disconnect();
      setMeasured(true);
    };
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    measure();
    return () => observer.disconnect();
  }, [active, measured]);

  useEffect(() => {
    const element = node.current!;
    if (!measured) return;
    watchMapTheme();
    const instance = L.map(element, {
      trackResize: false,
      zoomControl: false,
      attributionControl: true,
      zoomAnimation: !reducedMotion(),
      fadeAnimation: !reducedMotion(),
      markerZoomAnimation: !reducedMotion(),
      worldCopyJump: true,
    });
    let detach = () => {};
    const cleanup = () => {
      stopMode.current();
      detach();
      instance.remove();
      map.current = null;
      layer.current = null;
      fitted.current = null;
    };
    try {
      instance.setView(center ? [center.latitude, center.longitude] : [52.52, 13.405], 11);
      instance.attributionControl.setPrefix('<a href="https://leafletjs.com" target="_blank" rel="noopener noreferrer">Leaflet</a>');
      L.tileLayer(`${TILE_URL}/{z}/{x}/{y}.png`, {
        maxZoom: 19,
        attribution: `<a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener noreferrer">${OSM_ATTRIBUTION}</a>`,
        referrerPolicy: "strict-origin-when-cross-origin",
      } as L.TileLayerOptions).addTo(instance);
      layer.current = L.layerGroup().addTo(instance);
      map.current = instance;
      instance.on("moveend", () => render());
      stopMode.current = applyMapMode(instance, element, mode.current.gestures, zoomControl);
      detach = attachMapMode(instance, element, () => ({
        gestures: mode.current.gestures,
        onTap: mode.current.onTap,
        onHint: setHint,
        onResize: () => {
          fit.current();
          render();
        },
      }));
    } catch (error) {
      cleanup();
      throw error;
    }
    return cleanup;
  }, [measured]);

  useEffect(() => {
    const instance = map.current;
    const element = node.current;
    if (!active || !instance || !element) return;
    const wrapper = element.closest(".map");
    if (!wrapper) return;
    let cancelled = false;
    const frame = requestAnimationFrame(() => {
      const animations = wrapper.getAnimations();
      void Promise.allSettled(animations.map((animation) => animation.finished)).then(() => {
        if (cancelled || !element.clientWidth || !element.clientHeight) return;
        instance.invalidateSize({ pan: false, animate: false });
        fit.current();
        render();
      });
    });
    return () => {
      cancelled = true;
      cancelAnimationFrame(frame);
    };
  }, [active, measured]);

  function render() {
    const instance = map.current;
    const clusters = index.current;
    if (!instance || !clusters || !layer.current) return;
    const bounds = instance.getBounds();
    const zoom = Math.round(instance.getZoom());
    const features = [
      ...clusters.getClusters([bounds.getWest() - 1, bounds.getSouth() - 1, bounds.getEast() + 1, bounds.getNorth() + 1], zoom),
      ...standalone.current.map((pin) => ({ geometry: { coordinates: [pin.longitude, pin.latitude] }, properties: { pin } })),
    ];
    // Permanent tooltips (the tapped post's excerpt) outlive their marker on clearLayers: drop them.
    layer.current.eachLayer((marker) => { marker.unbindTooltip(); });
    layer.current.clearLayers();
    for (const feature of features) {
      const [longitude, latitude] = feature.geometry.coordinates;
      const props = feature.properties as Partial<ClusterProperties> & Partial<PinProps>;
      if (props.cluster) {
        const leaves = clusters.getLeaves(props.cluster_id!, 3).map((leaf) => leaf.properties.pin);
        const count = props.point_count!;
        const expansion = clusters.getClusterExpansionZoom(props.cluster_id!);
        // Count at the bottom left; the house keeps the bottom right, a handshake goes there
        // alone or at the top right next to the house.
        const kinds = props as Partial<ClusterKinds>;
        const home = (kinds.home ?? 0) > 0;
        const met = (kinds.met ?? 0) > 0;
        const action = expansion > 17 && kinds.current ? t("places.viewPeople") : t("places.zoomIn");
        const badges = `${home ? badge("home") : ""}${met ? badge("met", home ? "top" : "") : ""}${kinds.current ? badge("current", "top-left") : ""}`;
        const marker = L.marker([latitude, longitude], {
          icon: L.divIcon({
            className: "people-map-marker",
            iconSize: [56, 56],
            iconAnchor: [28, 28],
            html: `<span class="people-map-cluster">${leaves.map((pin) => `<img src="${escape(avatarSrc(pin))}" alt="">`).join("")}<b class="people-map-count">${count}</b>${badges}<span class="sr-only">${escape(nounRef.current === "posts" ? t("places.clusterPostsAction", { count, action }) : t("places.clusterPeopleAction", { count, action }))}</span></span>`,
          }),
          keyboard: true,
          riseOnHover: true,
        });
        marker.on("click", () => {
          if (expansion > 17) {
            const members = clusters.getLeaves(props.cluster_id!, Infinity).map((leaf) => leaf.properties.pin);
            if (openMany.current) {
              openMany.current(members.map((pin) => pin.id));
              return;
            }
            if (kinds.current) {
              const list = document.createElement("div");
              list.className = "people-map-met-card people-map-cluster-list";
              for (const pin of members) {
                const button = document.createElement("button");
                button.type = "button";
                button.className = "people-map-met-open";
                button.textContent = `${pin.name} · ${pin.place}`;
                button.addEventListener("click", () => {
                  instance.closePopup();
                  open.current(pin.personId ?? pin.id);
                });
                list.append(button);
              }
              L.popup({ className: "people-map-met-popup", offset: [0, -18], maxHeight: 240 })
                .setLatLng([latitude, longitude]).setContent(list).openOn(instance);
              return;
            }
          }
          const target = Math.min(expansion, 18);
          instance.flyTo([latitude, longitude], target, { duration: reducedMotion() ? 0 : 0.4 });
        });
        layer.current.addLayer(marker);
      } else if (props.pin) {
        const pin = props.pin;
        const timestamp = pin.created;
        const time = timestamp !== undefined && zoom >= 13
          ? `<span class="post-map-time" data-created="${timestamp}">${escape(formatPostTime(timestamp, nowRef.current, true))}</span>` : "";
        const marker = L.marker([latitude, longitude], {
          icon: L.divIcon({
            className: ["people-map-marker", pin.latest ? "latest-post-marker" : "", pin.highlight ? "focused-post-marker" : ""].filter(Boolean).join(" "),
            iconSize: [48, 48],
            iconAnchor: [24, 24],
            html: `<span class="people-map-avatar"><span class="people-map-pin ${pin.source}" title="${escape(pin.met ? t("places.pinWhereMet", { name: pin.name }) : pin.badge === "current" ? t("places.pinCurrentCity", { name: pin.name, city: pin.place }) : pin.name)}"><img src="${escape(avatarSrc(pin))}" alt=""></span>${pin.badge ? badge(pin.badge) : ""}${time}<span class="sr-only">${escape(pin.latest ? t("places.pinLatestPost", { name: pin.name }) : pin.met ? t("places.pinWhereMetA11y", { name: pin.name }) : pin.badge === "current" ? t("places.pinCurrentCity", { name: pin.name, city: pin.place }) : pin.name)}</span></span>`,
          }),
          keyboard: true,
          riseOnHover: true,
        });
        if (pin.met) {
          // Where you met: a tap shows the place and date first; the card opens the profile.
          const met = pin.met;
          const when = met.date ? meetingDetail(met.date) : "";
          const card = document.createElement("div");
          card.className = "people-map-met-card";
          card.setAttribute("role", "group");
          card.setAttribute("aria-label", t("places.whereMetName", { name: pin.name }));
          card.innerHTML = `<p class="who">${escape(pin.name)}</p><p class="where"><span class="people-map-met-icon">${HANDSHAKE_ICON}</span><span>${escape(met.name ? t("places.metAt", { place: met.name }) : t("places.whereMet"))}</span></p>${when ? `<p class="when">${escape(when)}</p>` : ""}<button type="button" class="people-map-met-open">${escape(t("places.viewProfile"))}</button>`;
          card.querySelector("button")!.addEventListener("click", () => {
            instance.closePopup();
            open.current(pin.personId ?? pin.id);
          });
          // A popup of the map, not of the marker: markers are redrawn on every move (the
          // popup's own auto-pan too), which would close a marker's popup at once.
          marker.on("click", () => {
            L.popup({ className: "people-map-met-popup", closeButton: true, autoPanPadding: [24, 96], offset: [0, -18], maxWidth: 260 })
              .setLatLng([latitude, longitude])
              .setContent(card)
              .openOn(instance);
            requestAnimationFrame(() => card.querySelector("button")?.focus({ preventScroll: true }));
          });
        } else marker.on("click", () => open.current(pin.personId ?? pin.id));
        // The tapped post's pin: its excerpt stays open above it like a small preview card.
        if (pin.highlight) marker.bindTooltip(escape(pin.name), { permanent: true, direction: "top", offset: [0, -26], className: "focused-post-tip" });
        layer.current.addLayer(marker);
      }
    }
  }

  useEffect(() => {
    const instance = map.current;
    if (!instance) return;
    const clusters = new Supercluster<PinProps, ClusterKinds>({
      radius: 60,
      extent: 256,
      maxZoom: 17,
      map: ({ pin }) => ({ home: pin.badge === "home" ? 1 : 0, met: pin.badge === "met" ? 1 : 0, current: pin.badge === "current" ? 1 : 0 }),
      reduce: (into, from) => { into.home += from.home; into.met += from.met; into.current += from.current; },
    });
    const validPins = pins.filter(validPoint);
    standalone.current = validPins.filter((pin) => pin.highlight);
    clusters.load(validPins.filter((pin) => !pin.highlight).map((pin) => ({ type: "Feature", geometry: { type: "Point", coordinates: [pin.longitude, pin.latitude] }, properties: { pin } })));
    index.current = clusters;
    // Fit once per set of people (first view, or after the filters change it), not on every update.
    const key = validPins.map((pin) => pin.id).sort().join("|");
    fit.current = () => {
      const size = instance.getSize();
      // A hidden or zero-size map cannot fit yet: try again once it has a size.
      if (!size.x || !size.y) return;
      const wanted = focusRef.current;
      if (wanted && validPoint(wanted) && wanted.stamp && wanted.stamp !== focused.current) {
        // A tapped post place: that spot, close up, instead of fitting all pins.
        focused.current = wanted.stamp;
        fitted.current = key;
        instance.setView([wanted.latitude, wanted.longitude], 16, { animate: false });
        return;
      }
      if (key === fitted.current) return;
      fitted.current = key;
      // The first view: the pins around the current city (farther ones join on zoom-out).
      const city = center && validPoint(center) ? center : undefined;
      const focus = initialPins(validPins, city);
      // Clear the floating top bar (and on the full map the tab bar).
      const full = mode.current.gestures === "full";
      if (focus.length > 1)
        instance.fitBounds(L.latLngBounds(focus.map((pin) => [pin.latitude, pin.longitude])), {
          // Never more padding than the map can spare (a small preview map).
          paddingTopLeft: [Math.min(full ? 64 : 40, size.x * 0.2), Math.min(full ? 110 : 84, size.y * 0.3)],
          paddingBottomRight: [Math.min(full ? 64 : 40, size.x * 0.2), Math.min(full ? 150 : 30, size.y * 0.3)],
          maxZoom: 14,
          animate: false,
        });
      else if (focus.length === 1) instance.setView([focus[0].latitude, focus[0].longitude], 14, { animate: false });
      else instance.setView(city ? [city.latitude, city.longitude] : [52.52, 13.405], 11, { animate: false });
    };
    fit.current();
    render();
  }, [measured, pinKey, center?.latitude, center?.longitude]);

  // A new tap on a post place while the map is open: centre there again.
  useEffect(() => {
    if (!focus?.stamp || !map.current) return;
    fit.current();
    render();
  }, [focus?.stamp]);

  useEffect(() => {
    for (const label of node.current?.querySelectorAll<HTMLElement>(".post-map-time") ?? []) {
      label.textContent = formatPostTime(Number(label.dataset.created), now, true);
    }
  }, [now]);

  // Mini ↔ full: the same instance only switches handlers and the +/- control.
  useLayoutEffect(() => {
    const instance = map.current;
    if (!instance) return;
    stopMode.current();
    stopMode.current = applyMapMode(instance, node.current!, gestures, zoomControl);
  }, [gestures]);

  // Leaflet owns the canvas element.
  return (
    <div className="people-map" role="region" aria-label={label ?? t("places.mapOfPeople")} data-gestures={gestures} data-component="PeopleMap">
      <div ref={node} className="people-map-canvas" />
      {children}
      <p className="map-mode-hint" data-shown={hint || undefined} aria-hidden="true">
        {t("places.twoFingers")}
      </p>
    </div>
  );
}
