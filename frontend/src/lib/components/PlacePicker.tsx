import { Suspense, lazy, useEffect, useRef, useState, type KeyboardEvent } from "react";
import "./PlacePicker.css";
import "#lib/map-pin.css";
import { currentPosition, locationGranted, nearbyPlaces, searchPlaces, type NearbyPlace } from "#lib/places";
import { placePinSvg } from "#lib/map-pin-svg";
import type { GeoPoint, MeetingPlace } from "#lib/types";

// The Leaflet map loads with the picker's first opening, not with every form.
const PlaceMap = lazy(() => import("./PlaceMap"));

interface Props {
  value: MeetingPlace | null;
  onChange: (place: MeetingPlace | null) => void;
  /** Called once a position is known (used to prefill the home city). */
  onLocated?: (position: { latitude: number; longitude: number }) => void;
  /** Where the map opens without your position: home city or the last place used. */
  fallback?: GeoPoint;
  /** After a scan: locate right away when location is already granted (never prompts by itself). */
  autoLocate?: boolean;
  /** Events and spaces: the closest one within 300 m is preferred over map places. */
  gatherings?: MeetingPlace[];
}

/** idle: compact button · locating · here: your position is known · search: no position (denied/unavailable). */
type Stage = "idle" | "locating" | "here" | "search";
type Nearby = "loading" | "ready" | "failed" | null;

function distanceLabel(metres: number) {
  return metres < 1000 ? `${Math.max(5, Math.round(metres / 5) * 5)} m` : `${(metres / 1000).toFixed(1)} km`;
}
const located = (place: MeetingPlace | null | undefined): place is MeetingPlace & GeoPoint =>
  typeof place?.latitude === "number" && typeof place?.longitude === "number";
/** Berlin centre: the demo's last resort when nothing else is known. */
const DEFAULT_CENTER: GeoPoint = { latitude: 52.52, longitude: 13.405 };

/**
 * "Where did you meet?" Location is requested only when "Add where you met" is tapped.
 * Granted: a real OSM map at your position with the teardrop pin and the nearby places
 * (closest preselected). Denied or unavailable: the place search right away and a real
 * map at the home city (or the last place used) where a tap or a drag sets the pin.
 * Never a drawn placeholder map.
 */
const GATHERING_RADIUS_M = 300;
function metres(a: GeoPoint, b: GeoPoint) {
  const rad = Math.PI / 180;
  const dLat = (b.latitude - a.latitude) * rad;
  const dLon = (b.longitude - a.longitude) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.latitude * rad) * Math.cos(b.latitude * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.sqrt(h));
}

export default function PlacePicker({ value, onChange, onLocated, fallback, autoLocate = false, gatherings = [] }: Props) {
  const [stage, setStage] = useState<Stage>(value ? "search" : "idle");
  const [nearbyState, setNearbyState] = useState<Nearby>(null);
  const [position, setPosition] = useState<GeoPoint | null>(null);
  const [nearby, setNearby] = useState<NearbyPlace[]>([]);
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<MeetingPlace[]>([]);
  const [searching, setSearching] = useState(false);
  const valueRef = useRef(value);
  valueRef.current = value;
  const searchRef = useRef<HTMLInputElement>(null);

  async function locate() {
    if (stage !== "idle") return;
    setStage("locating");
    let here: GeoPoint;
    try {
      const fix = await currentPosition();
      here = { latitude: fix.coords.latitude, longitude: fix.coords.longitude };
    } catch {
      // No dead end: search for the place, or set the pin on the map.
      setStage("search");
      requestAnimationFrame(() => searchRef.current?.focus({ preventScroll: true }));
      return;
    }
    setPosition(here);
    onLocated?.(here);
    setStage("here");
    setNearbyState("loading");
    try {
      const found = await nearbyPlaces(here.latitude, here.longitude, AbortSignal.timeout(12000));
      // A nearby event or space comes first: that is most likely where you met.
      const gathering = gatherings
        .filter((place): place is MeetingPlace & GeoPoint => located(place))
        .map((place) => ({ place, distance: metres(here, place) }))
        .filter(({ distance }) => distance <= GATHERING_RADIUS_M)
        .sort((a, b) => a.distance - b.distance)[0];
      const places: NearbyPlace[] = gathering
        ? [{ ...gathering.place, id: `gathering:${gathering.place.name}`, kind: "Event or space", distance: gathering.distance }, ...found]
        : found;
      setNearby(places);
      setNearbyState("ready");
      if (!valueRef.current) onChange(places[0] ?? { name: "Here", ...here, source: "here" });
    } catch {
      setNearbyState("failed");
      if (!valueRef.current) onChange({ name: "Here", ...here, source: "here" });
    }
  }

  // After a scan, "where you met" fills in from your position when location is already allowed.
  useEffect(() => {
    if (!autoLocate || valueRef.current) return;
    let active = true;
    void locationGranted().then((granted) => {
      if (active && granted) void locate();
    });
    return () => {
      active = false;
    };
  }, [autoLocate]);

  useEffect(() => {
    const text = query.trim();
    if (text.length < 3) {
      setResults([]);
      setSearching(false);
      return;
    }
    const abort = new AbortController();
    setSearching(true);
    const timer = setTimeout(() => {
      searchPlaces(text, position ?? (located(value) ? value : fallback), abort.signal)
        .then((places) => setResults(places))
        .catch(() => !abort.signal.aborted && setResults([]))
        .finally(() => !abort.signal.aborted && setSearching(false));
    }, 300);
    return () => {
      clearTimeout(timer);
      abort.abort();
    };
  }, [query, position]);

  function choose(place: MeetingPlace) {
    onChange(place);
    setQuery("");
    setResults([]);
  }

  /** A tap on the map or a dragged pin: keep the chosen place's name, move its spot. */
  function pick(point: GeoPoint) {
    const current = valueRef.current;
    onChange(current ? { ...current, ...point } : { name: "Pinned place", ...point, source: "here" });
  }

  function keyDown(event: KeyboardEvent<HTMLInputElement>) {
    if (event.key !== "Enter") return;
    event.preventDefault();
    const text = query.trim();
    if (!text) return;
    choose(results[0] && results[0].name.toLocaleLowerCase() === text.toLocaleLowerCase() ? results[0] : { name: text, source: "typed" });
  }

  if (stage === "idle" || stage === "locating")
    return (
      <div className="place-picker compact" role="group" aria-label="Where did you meet?">
        <button type="button" className="place-add" onClick={() => void locate()} disabled={stage === "locating"} aria-describedby="place-add-hint">
          <span className="place-pin place-add-pin" aria-hidden="true" dangerouslySetInnerHTML={{ __html: placePinSvg() }} />
          <span className="place-add-text">{stage === "locating" ? "Finding where you are…" : "Add where you met"}</span>
          <small id="place-add-hint" className="place-add-hint">
            Recommended
          </small>
        </button>
      </div>
    );

  const pin = located(value) ? { latitude: value.latitude, longitude: value.longitude } : stage === "here" ? position : null;
  const center = pin ?? position ?? fallback ?? DEFAULT_CENTER;
  const message =
    stage === "here"
      ? nearbyState === "loading"
        ? "Looking for places nearby…"
        : nearbyState === "failed"
          ? "Nearby places couldn't load. Search for the place, or keep this spot."
          : nearbyState === "ready" && !nearby.length
            ? "No named places nearby. Keep this spot or search for the place."
            : ""
      : "";

  return (
    <div className="place-picker" role="group" aria-labelledby="place-picker-title">
      <span id="place-picker-title" className="place-picker-title">
        Where did you meet?
      </span>
      <Suspense fallback={<div className="place-map" aria-hidden="true" />}>
        <PlaceMap center={center} pin={pin} onPick={pick} />
      </Suspense>
      <div className="place-picker-controls">
        {value ? (
          <p className="place-picker-chosen">
            <strong>{value.name}</strong>
            {value.address || value.city ? <small>{[value.address, value.city].filter(Boolean).join(" · ")}</small> : null}
          </p>
        ) : null}
        <input
          ref={searchRef}
          aria-label="Where did you meet?"
          aria-describedby={stage === "search" && !value ? "place-search-hint" : undefined}
          placeholder={value ? "Search another place" : "Search for the place you met"}
          value={query}
          autoComplete="off"
          enterKeyHint="done"
          onKeyDown={keyDown}
          onChange={(event) => setQuery(event.currentTarget.value)}
        />
        {stage === "search" && !value ? (
          <p id="place-search-hint" className="place-picker-status">
            Search for the place you met, or tap the map to set the pin.
          </p>
        ) : null}
        {message ? (
          <p className="place-picker-status" role="status">
            {message}
          </p>
        ) : null}
        {results.length ? (
          <ul className="place-picker-results" aria-label="Place suggestions">
            {results.map((place, index) => (
              <li key={`${place.name}-${index}`}>
                <button type="button" onClick={() => choose(place)}>
                  <strong>{place.name}</strong>
                  {place.address || place.city ? <small>{[place.address, place.city].filter(Boolean).join(" · ")}</small> : null}
                </button>
              </li>
            ))}
          </ul>
        ) : searching ? (
          <p className="place-picker-status">Searching…</p>
        ) : null}
        {nearby.length && !query.trim() ? (
          <div className="place-picker-nearby" role="radiogroup" aria-label="Nearby places">
            {nearby.slice(0, 6).map((place) => {
              const selected = value?.source === "nearby" && value.name === place.name && value.latitude === place.latitude;
              return (
                <button key={place.id} type="button" role="radio" aria-checked={selected} onClick={() => choose(place)}>
                  <strong>{place.name}</strong>
                  <small>
                    {place.kind} · {distanceLabel(place.distance)}
                  </small>
                </button>
              );
            })}
          </div>
        ) : null}
        {value ? (
          <button type="button" className="place-picker-clear" onClick={() => onChange(null)}>
            Remove place
          </button>
        ) : null}
      </div>
    </div>
  );
}
