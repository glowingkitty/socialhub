import { Suspense, lazy, useEffect, useId, useMemo, useRef, useState, type KeyboardEvent } from "react";
import "./PlacePicker.css";
import "#lib/map-pin.css";
import { currentPosition, locationGranted, nearbyPlaces, searchPlaces, type NearbyPlace } from "#lib/places";
import { placePinSvg } from "#lib/map-pin-svg";
import { GATHERING_RADIUS_M, mergeGatheringVenue, metres, nearestGathering, type GatheringPlace } from "#lib/gathering-geo";
import type { EventItem, GeoPoint, MeetingPlace, SpaceItem } from "#lib/types";
import { dropMapDuplicates, rankMetEntries, type MetEntry } from "#lib/met-default";
import SectionHeader from "./SectionHeader";
import { t, useLanguage } from "#lib/i18n";
import type { PlainKey } from "#lib/gatherings";
import { formatNumber } from "#lib/i18n/format";

// The Leaflet map loads with the picker's first opening, not with every form.
const PlaceMap = lazy(() => import("./PlaceMap"));

interface Props {
  value: MeetingPlace | null;
  onChange: (place: MeetingPlace | null) => void;
  /** Called once a position is known (used to prefill the home city). */
  onLocated?: (position: { latitude: number; longitude: number }) => void;
  /** Where the map opens without your position: home city or the last place used. */
  fallback?: GeoPoint;
  /** A photo position biases the map and search without choosing a location. */
  photoPosition?: GeoPoint;
  /** After a scan: locate right away when location is already granted (never prompts by itself). */
  autoLocate?: boolean;
  /** Events and spaces: the closest one within 300 m is preferred over map places (events only
   * from 2 h before they start until 2 h after they end; `gatheringLabel`). */
  gatherings?: GatheringPlace[];
  /** What the place is for: where you met someone (add contact) or where a post is from (composer). */
  purpose?: PlacePurpose;
  /** Look up your position as soon as the picker opens (the person just asked for a place). */
  startLocating?: boolean;
  inSheet?: boolean;
  previousPlaces?: MeetingPlace[];
  /**
   * SocialHub's own events and spaces (docs/specs/met-default.md): listed first, nearby and matching
   * the search, with the map's places only below them. A chosen one carries its event/space link.
   */
  socialhub?: { events: EventItem[]; spaces: SpaceItem[] };
}

export type PlacePurpose = "met" | "post" | "chat";

/** The picker's wording per purpose; lookups, map and choices are the same for both. */
const COPY: Record<PlacePurpose, { title: PlainKey; add: PlainKey; search: PlainKey; hint: PlainKey; map: PlainKey }> = {
  met: {
    title: "places.metTitle",
    add: "places.metAdd",
    search: "places.metSearch",
    hint: "places.metHint",
    map: "places.metMap",
  },
  chat: {
    title: "chats.sharePlace",
    add: "chats.sharePlace",
    search: "places.postSearch",
    hint: "places.postHint",
    map: "places.postMap",
  },
  post: {
    title: "places.postTitle",
    add: "places.postAdd",
    search: "places.postSearch",
    hint: "places.postHint",
    map: "places.postMap",
  },
};

/** idle: compact button · locating · here: your position is known · search: no position (denied/unavailable). */
type Stage = "idle" | "locating" | "here" | "search";
type Nearby = "loading" | "ready" | "failed" | null;

function distanceLabel(metres: number) {
  return metres < 1000
    ? formatNumber(Math.max(5, Math.round(metres / 5) * 5), { style: "unit", unit: "meter" })
    : formatNumber(metres / 1000, { style: "unit", unit: "kilometer", minimumFractionDigits: 1, maximumFractionDigits: 1 });
}
const located = (place: MeetingPlace | null | undefined): place is MeetingPlace & GeoPoint =>
  typeof place?.latitude === "number" && typeof place?.longitude === "number";
/** Berlin centre: the demo's last resort when nothing else is known. */
const DEFAULT_CENTER: GeoPoint = { latitude: 52.52, longitude: 13.405 };

/**
 * The one place picker: "Where did you meet?" in the contact form and "Where is this post from?"
 * in the post composer (same lookups, map and choices). Location is requested only when the
 * person asks for it ("Add where you met", or "Add location" in the composer).
 * Granted: a real OSM map at your position with the teardrop pin and the nearby places
 * (closest preselected). Denied or unavailable: the place search right away and a real
 * map at the home city (or the last place used) where a tap or a drag sets the pin.
 * Never a drawn placeholder map.
 */
const PREVIOUS_RADIUS_M = 1_500;

export default function PlacePicker({ value, onChange, onLocated, fallback, photoPosition, autoLocate = false, gatherings = [], purpose = "met", startLocating = false, inSheet = false, previousPlaces = [], socialhub }: Props) {
  useLanguage();
  const keys = COPY[purpose];
  const copy = { title: t(keys.title), add: t(keys.add), search: t(keys.search), hint: t(keys.hint), map: t(keys.map) };
  const ids = useId();
  const [stage, setStage] = useState<Stage>(value || photoPosition ? "search" : "idle");
  /** Location was refused or unavailable: the composer's "Find places near me" is not offered again. */
  const [unavailable, setUnavailable] = useState(false);
  const [nearbyState, setNearbyState] = useState<Nearby>(null);
  const [position, setPosition] = useState<GeoPoint | null>(null);
  const [nearby, setNearby] = useState<NearbyPlace[]>([]);
  const [query, setQuery] = useState("");
  const [showNearby, setShowNearby] = useState(true);
  const [results, setResults] = useState<MeetingPlace[]>([]);
  const [searching, setSearching] = useState(false);
  const valueRef = useRef(value);
  valueRef.current = value;
  // A lookup that finishes after the picker closed (the composer closes it on "Just the city")
  // must not choose a place any more.
  const open = useRef(true);
  useEffect(() => {
    open.current = true;
    return () => {
      open.current = false;
    };
  }, []);
  const searchRef = useRef<HTMLInputElement>(null);
  // A default filled in after the picker opened (met-default.ts) shows as the chosen place.
  useEffect(() => {
    if (value && stage === "idle") setStage("search");
  }, [value, stage]);
  // SocialHub's own events and spaces: near the device (or the chosen place), or matching the search.
  const around = position ?? (located(value) ? { latitude: value.latitude, longitude: value.longitude } : null);
  const entries = useMemo<MetEntry[]>(
    () => (socialhub ? rankMetEntries({ query, position: around, now: new Date(), events: socialhub.events, spaces: socialhub.spaces }) : []),
    [socialhub, query, around?.latitude, around?.longitude],
  );

  /** `again`: the composer reopened with a place chosen earlier and asks for the nearby list. */
  async function locate(again = false) {
    if (stage !== "idle" && !again) return;
    setStage("locating");
    let here: GeoPoint;
    try {
      const fix = await currentPosition();
      here = { latitude: fix.coords.latitude, longitude: fix.coords.longitude };
    } catch {
      if (!open.current) return;
      // No dead end: search for the place, or set the pin on the map.
      setUnavailable(true);
      setStage("search");
      requestAnimationFrame(() => searchRef.current?.focus({ preventScroll: true }));
      return;
    }
    if (!open.current) return;
    setPosition(here);
    onLocated?.(here);
    setStage("here");
    setNearbyState("loading");
    const previous = previousPlaces
      .filter(located)
      .map((place) => ({ ...place, id: `previous:${place.name}:${place.latitude}:${place.longitude}`, kind: t("places.usedBefore"), distance: metres(here, place) }))
      .filter(({ distance }) => distance <= PREVIOUS_RADIUS_M)
      .sort((a, b) => a.distance - b.distance)
      .filter((place, index, list) => list.findIndex(({ id }) => id === place.id) === index);
    // A nearby event (only while it is on, about to start or just ended) or space comes first:
    // that is most likely where you met.
    const gathering = socialhub ? null : nearestGathering(here, gatherings, new Date());
    const nearGathering: NearbyPlace[] = gathering
      ? [{ ...gathering.place, id: `gathering:${gathering.place.name}`, kind: gathering.label, distance: gathering.distance }]
      : [];
    // SocialHub's own events and spaces around you: listed first; one within 300 m is preselected.
    const hereEntries = socialhub ? rankMetEntries({ query: "", position: here, now: new Date(), events: socialhub.events, spaces: socialhub.spaces }) : [];
    const closest = hereEntries.find(({ distance }) => distance !== null && distance <= GATHERING_RADIUS_M)?.place;
    const notUsed = (place: NearbyPlace) => !previous.some((used) => located(place) && used.name === place.name && metres(used, place) < 30);
    try {
      const found = dropMapDuplicates(await nearbyPlaces(here.latitude, here.longitude, AbortSignal.timeout(12000)), hereEntries);
      if (!open.current) return;
      // A space that is also on the map is listed once (as the space, with the map's city).
      const merged = mergeGatheringVenue(nearGathering[0], found);
      const ranked = [...previous, ...[...(merged.gathering ? [merged.gathering] : []), ...merged.found].filter(notUsed)];
      setNearby(ranked);
      setNearbyState("ready");
      if (!valueRef.current) onChange(closest ?? ranked[0] ?? { name: t("places.here"), ...here, source: "here" });
    } catch {
      if (!open.current) return;
      // Map places failed; the nearby event or space and the places used before still help.
      const kept = [...previous, ...nearGathering.filter(notUsed)];
      setNearbyState("failed");
      setNearby(kept);
      if (!valueRef.current) onChange(closest ?? kept[0] ?? { name: t("places.here"), ...here, source: "here" });
    }
  }

  // The composer opens the picker only when asked for a place, so it may locate right away.
  useEffect(() => {
    if (startLocating && !valueRef.current && !photoPosition) void locate();
  }, []);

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
      searchPlaces(text, position ?? (located(value) ? value : photoPosition ?? fallback), abort.signal)
        .then((places) => { if (!abort.signal.aborted) setResults(places); })
        .catch(() => !abort.signal.aborted && setResults([]))
        .finally(() => !abort.signal.aborted && setSearching(false));
    }, 300);
    return () => {
      clearTimeout(timer);
      abort.abort();
    };
  }, [query, position, photoPosition, value, fallback]);

  function choose(place: MeetingPlace) {
    onChange(place);
    setQuery("");
    setResults([]);
    setSearching(false);
    setShowNearby(false);
  }

  /** A tap on the map or a dragged pin: keep the chosen place's name, move its spot. */
  function pick(point: GeoPoint) {
    const current = valueRef.current;
    // Moving the pin away from a SocialHub event or space ends the link to it.
    const moved = current && located(current) ? metres(current, point) > 50 : false;
    const base = current && moved ? { ...current, eventId: undefined, spaceId: undefined } : current;
    onChange(base ? { ...base, ...point } : { name: t("places.pinned"), ...point, source: "here" });
  }

  function keyDown(event: KeyboardEvent<HTMLInputElement>) {
    if (event.key !== "Enter") return;
    event.preventDefault();
    const text = query.trim();
    if (!text) return;
    choose(results[0] && results[0].name.toLocaleLowerCase() === text.toLocaleLowerCase() ? results[0] : { name: text, source: "typed" });
  }

  if (!inSheet && (stage === "idle" || (stage === "locating" && !value)))
    return (
      <div className="place-picker compact" role="group" aria-label={copy.title}>
        <button type="button" className="place-add" onClick={() => void locate()} disabled={stage === "locating"} aria-describedby={`${ids}-add-hint`}>
          <span className="place-pin place-add-pin" aria-hidden="true" dangerouslySetInnerHTML={{ __html: placePinSvg() }} />
          <span className="place-add-text">{stage === "locating" ? t("places.locating") : copy.add}</span>
          <small id={`${ids}-add-hint`} className="place-add-hint">
            {t("places.recommended")}
          </small>
        </button>
      </div>
    );

  // The map's places come below SocialHub's: the one that is a listed space is not repeated.
  const shownResults = dropMapDuplicates(results, entries);

  const pin = located(value) ? { latitude: value.latitude, longitude: value.longitude } : stage === "here" ? position : null;
  const center = pin ?? position ?? photoPosition ?? fallback ?? DEFAULT_CENTER;
  const message =
    stage === "here"
      ? nearbyState === "loading"
        ? t("places.nearbyLoading")
        : nearbyState === "failed"
          ? t("places.nearbyFailed")
          : nearbyState === "ready" && !nearby.length
            ? t("places.nearbyNone")
            : ""
      : "";

  return (
    <div className="place-picker" role="group" aria-label={inSheet ? copy.title : undefined} aria-labelledby={inSheet ? undefined : `${ids}-title`}>
      {!inSheet && <span id={`${ids}-title`} className="place-picker-title">
        {copy.title}
      </span>}
      <Suspense fallback={<div className="place-map" aria-hidden="true" />}>
        <PlaceMap center={center} pin={pin} onPick={pick} label={copy.map} />
      </Suspense>
      <div className="place-picker-controls">
        {value ? (
          <p className="place-picker-chosen" role="status" aria-label={t("places.selected")}>
            <strong>{value.name}</strong>
            {value.address || value.city || value.eventId || value.spaceId ? (
              <small>{[value.eventId ? t("places.kindEvent") : value.spaceId ? t("places.kindSpace") : "", value.address, value.city].filter(Boolean).join(" · ")}</small>
            ) : null}
          </p>
        ) : null}
        <input
          ref={searchRef}
          aria-label={copy.title}
          aria-describedby={stage === "search" && !value ? `${ids}-hint` : undefined}
          placeholder={value ? t("places.searchAnother") : copy.search}
          value={query}
          autoComplete="off"
          enterKeyHint="done"
          onKeyDown={keyDown}
          onChange={(event) => setQuery(event.currentTarget.value)}
        />
        {stage === "search" && !value ? (
          <p id={`${ids}-hint`} className="place-picker-status">
            {copy.hint}
          </p>
        ) : null}
        {message ? (
          <p className="place-picker-status" role="status">
            {message}
          </p>
        ) : null}
        {entries.length && (showNearby || query.trim()) ? (
          <section className="place-picker-section" data-testid="place-picker-socialhub">
            <SectionHeader glyph="events">{t("places.onSocialHub")}</SectionHeader>
            <ul className="place-picker-results" aria-label={t("places.onSocialHub")}>
              {entries.map((entry) => {
                const selected = value?.eventId === entry.place.eventId && value?.spaceId === entry.place.spaceId && value?.name === entry.place.name;
                return (
                  <li key={`${entry.kind}:${entry.place.eventId ?? entry.place.spaceId}`}>
                    <button type="button" aria-pressed={selected} onClick={() => choose(entry.place)}>
                      <strong>{entry.place.name}</strong>
                      <small>
                        {[entry.label ?? t(entry.kind === "event" ? "places.kindEvent" : "places.kindSpace"), entry.distance !== null ? distanceLabel(entry.distance) : ""].filter(Boolean).join(" · ")}
                      </small>
                    </button>
                  </li>
                );
              })}
            </ul>
          </section>
        ) : null}
        {entries.length && (showNearby || query.trim()) && (shownResults.length || (showNearby && nearby.length && !query.trim())) ? (
          <SectionHeader glyph="pin">{t("places.otherPlaces")}</SectionHeader>
        ) : null}
        {query.trim().length >= 3 && shownResults.length ? (
          <ul className="place-picker-results" aria-label={t("places.suggestions")}>
            {shownResults.map((place, index) => (
              <li key={`${place.name}-${index}`}>
                <button type="button" onClick={() => choose(place)}>
                  <strong>{place.name}</strong>
                  {place.address || place.city ? <small>{[place.address, place.city].filter(Boolean).join(" · ")}</small> : null}
                </button>
              </li>
            ))}
          </ul>
        ) : searching ? (
          <p className="place-picker-status">{t("places.searching")}</p>
        ) : null}
        {showNearby && nearby.length && !query.trim() ? (
          <div className="place-picker-nearby" role="radiogroup" aria-label={t("places.nearby")}>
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
        {purpose === "post" && !position && !unavailable ? (
          <button type="button" className="place-picker-locate" onClick={() => void locate(true)} disabled={stage === "locating"}>
            {stage === "locating" ? t("places.locating") : copy.add}
          </button>
        ) : null}
        {value ? (
          <button type="button" className="place-picker-clear" onClick={() => { onChange(null); setShowNearby(true); }}>
            {t("places.remove")}
          </button>
        ) : null}
      </div>
    </div>
  );
}
