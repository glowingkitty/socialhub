import { REAL_BACKEND } from "#lib/backend";
import { pinchExpandEvent } from "#lib/pinch-navigation";
import { Suspense, lazy, useLayoutEffect, useRef, useState } from "react";
import { useStore } from "#lib/store";
import "./CommunityMap.css";
import { knownCity, mapsHref } from "#lib/places";
import { circleContext } from "#lib/circles";
import { demo } from "#lib/demo";
import { gatheringPoint } from "#lib/gathering-geo";
import { eventDate } from "#lib/list-groups";
import MapClusterSheet from "./MapClusterSheet";
import MapBoundary from "./MapBoundary";
import { t } from "#lib/i18n";
import type { EventItem, SpaceItem } from "#lib/types";

// Leaflet loads with the first map on screen, not with the app.
const CommunityLeaflet = lazy(() => import("./CommunityLeaflet"));

function eventStart(event: EventItem) {
  return (event.startsAt ? Date.parse(event.startsAt) : eventDate(event.date, event.time)?.getTime()) || Number.MAX_SAFE_INTEGER;
}

interface Props {
  kind: "event" | "space";
  items: (EventItem | SpaceItem)[];
  selectedId?: string;
  onSelect: (id: string) => void;
  /**
   * Overview mini map: directly interactive (cooperative gestures), and a tap expands it
   * exactly like the map button. `expanded` is the full-screen state.
   */
  onExpand?: () => void;
  expanded?: boolean;
}

/**
 * Events/spaces on a real OpenStreetMap map.
 * - Overview (onExpand): pan/zoom in place; a tap (not a drag) expands it to full screen.
 * - One place (detail pages): a still map; tapping it opens the place in the maps app.
 * - Several places without expand (detail rail): pan/zoom in place.
 */
export default function CommunityMap({ kind, items, selectedId = "", onSelect, onExpand, expanded = false }: Props) {
  useStore();
  const [cluster, setCluster] = useState<(EventItem | SpaceItem)[]>([]);
  const map = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const element = map.current;
    if (!element || !onExpand || expanded) return;
    element.addEventListener(pinchExpandEvent, onExpand);
    return () => element.removeEventListener(pinchExpandEvent, onExpand);
  }, [onExpand, expanded]);
  if (REAL_BACKEND) items = items.filter((item) => item.latitude !== undefined && item.longitude !== undefined);
  const label = kind === "event" ? t("places.mapOfEvents") : t("places.mapOfSpaces");
  const single = !onExpand && items.length === 1 ? items[0] : null;
  const point = single ? gatheringPoint(single) : null;
  // A hidden address has no spot to open in a maps app (the circle's centre is not the place).
  const href = single && point && !("addressHidden" in single && single.addressHidden) ? mapsHref({ label: single.address, ...point }) : undefined;
  // The first view fits the places around the current city (farther ones join on zoom-out).
  const center = knownCity(circleContext(demo.me).city);
  return (
    <div ref={map} data-pinch-expand={!!onExpand && !expanded || undefined} role="region" aria-label={label} className="map osm" data-component="CommunityMap">
      <MapBoundary>
        <Suspense fallback={null}>
          <CommunityLeaflet
            kind={kind}
            items={items}
            selectedId={selectedId}
            onSelect={onSelect}
            onOpenCluster={members => setCluster([...members].sort((a, b) => {
              if (kind === "event") return eventStart(a as EventItem) - eventStart(b as EventItem) || a.title.localeCompare(b.title);
              return a.title.localeCompare(b.title);
            }))}
            gestures={expanded ? "full" : single ? "none" : "cooperative"}
            fullscreen={expanded}
            onTap={onExpand}
            center={center}
          />
        </Suspense>
      </MapBoundary>
      {cluster.length > 0 && <MapClusterSheet
        heading={t(kind === "event" ? "places.clusterEventsTitle" : "places.clusterSpacesTitle", { count: cluster.length })}
        rows={cluster.map(item => ({
          id: item.id, title: item.title,
          detail: "date" in item ? [item.date, item.time].filter(Boolean).join(" · ") : item.address,
        }))}
        onClose={() => setCluster([])} onOpen={id => { setCluster([]); onSelect(id); }} />}
      {single && href ? (
        <a
          className="map-open"
          href={href}
          target={href.startsWith("http") ? "_blank" : undefined}
          rel="noopener noreferrer"
          aria-label={t("places.openInMapsTitle", { title: single.title })}
          data-component="CommunityMap"
        />
      ) : null}
    </div>
  );
}
