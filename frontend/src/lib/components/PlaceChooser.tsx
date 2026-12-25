import { Suspense, lazy, useEffect, useId, useMemo, useRef, useState, type KeyboardEvent } from "react";
import BottomSheet from "./BottomSheet";
import MentionIcon from "./MentionIcon";
import { t, useLanguage } from "#lib/i18n";
import { demo } from "#lib/demo";
import { useStore } from "#lib/store";
import { backend } from "#lib/backend";
import { congressEvents } from "#lib/conference-schedule";
import { pictureSrc } from "#lib/media";
import { currentPosition, locationGranted, nearbyPlaces, searchPlaces } from "#lib/places";
import { nameSpot } from "#lib/post-place-name";
import { metres } from "#lib/gathering-geo";
import { ALL_PLACE_KINDS, placeRows, placeSections, type OtherPlace, type PlaceChoice, type PlaceChoiceKind, type PlaceRow } from "#lib/place-choices";
import type { EventItem, GeoPoint, MeetingPlace, SpaceItem } from "#lib/types";
import "./PlaceChooser.css";

// The map loads only when someone opens it to choose a point by hand.
const PlaceMap = lazy(() => import("./PlaceMap"));

export type PlaceChooserPurpose = "post" | "chat" | "project" | "event" | "met";

export interface PlaceChooserProps {
  open: boolean;
  purpose: PlaceChooserPurpose;
  /** The rows offered (default all). Projects: ["event", "space", "place", "text"]. */
  allow?: readonly PlaceChoiceKind[];
  /** One tap picks; the sheet closes itself right after. */
  onPick: (choice: PlaceChoice) => void;
  onClose: () => void;
  /** Opens with the map instead of the lists. */
  startMap?: boolean;
  /** Instead of "Add a place", e.g. when only events are offered. */
  heading?: string;
  /** "Only the city": the city the caller already knows (profile or position). */
  city?: MeetingPlace;
  /** Posts: only the country, by name. */
  country?: string;
  /** A position that needs no permission, e.g. where the post's photo was taken. */
  photoPosition?: GeoPoint;
  /** Tests and previews: these lists instead of the device's. */
  source?: { events: EventItem[]; spaces: SpaceItem[]; meId?: string; now?: number };
}

type Locating = "idle" | "locating" | "ready" | "unavailable";
const SEARCH_DELAY_MS = 300;
const DEFAULT_CENTER: GeoPoint = { latitude: 52.52, longitude: 13.405 };

/**
 * The one place picker (docs/specs/place-picker.md), shared by posts, chats, projects and events.
 * It looks like the "@" list: a search field, then Here now, Events, Spaces, "Only the city" and
 * Other places from the map search last. Nothing is preselected; one tap chooses and closes.
 * Your position is asked for only when you tap "Show what's near me" (or was granted before),
 * and is compared with the lists here on the device. The map is behind the map button.
 * For a project the typed words go to the map search only after a tap on "Search the map":
 * a project's place is often private ("my kitchen"), so typing alone sends nothing.
 */
export default function PlaceChooser(props: PlaceChooserProps) {
  return props.open ? <PlaceChooserSheet {...props} /> : null;
}

function PlaceChooserSheet({ purpose, allow, onPick, onClose, heading, city, country, photoPosition, source, startMap = false }: PlaceChooserProps) {
  useStore();
  useLanguage();
  const ids = useId();
  const [query, setQuery] = useState("");
  const [here, setHere] = useState<GeoPoint | null>(null);
  const [locating, setLocating] = useState<Locating>("idle");
  const [nearby, setNearby] = useState<OtherPlace[]>([]);
  const [found, setFound] = useState<OtherPlace[]>([]);
  const [searching, setSearching] = useState<"" | "busy" | "failed">("");
  /** The words the map search was asked for by a tap (projects). */
  const [asked, setAsked] = useState("");
  const [map, setMap] = useState<GeoPoint | null | false>(startMap ? null : false);
  const [naming, setNaming] = useState(false);
  const alive = useRef(true);
  useEffect(() => () => { alive.current = false; }, []);
  const kinds = new Set<PlaceChoiceKind>(allow ?? ALL_PLACE_KINDS);
  const position = here ?? photoPosition ?? null;
  const typed = query.trim();
  const searchOnTap = purpose === "project";
  const mapWaits = searchOnTap && asked !== typed;

  // The lists this device holds; load them once like the Spaces and Events pages do.
  useEffect(() => {
    if (source) return;
    if (!demo.spaces.length) void backend().spaces?.refresh().catch(() => undefined);
    if (!demo.events.length) void backend().events?.refresh().catch(() => undefined);
  }, []);
  // Already allowed: use the position without asking. Otherwise only after "Show what's near me".
  useEffect(() => {
    let active = true;
    void locationGranted().then((granted) => { if (active && granted) void locate(); });
    return () => { active = false; };
  }, []);

  async function locate() {
    setLocating("locating");
    let point: GeoPoint;
    try {
      const fix = await currentPosition();
      point = { latitude: fix.coords.latitude, longitude: fix.coords.longitude };
    } catch {
      if (alive.current) setLocating("unavailable");
      return;
    }
    if (!alive.current) return;
    setHere(point);
    setLocating("ready");
    if (!kinds.has("place")) return;
    const places = await nearbyPlaces(point.latitude, point.longitude, AbortSignal.timeout(12000)).catch(() => []);
    if (alive.current) setNearby(places);
  }

  // Typed text searches the map too (projects: only after a tap); the lists filter at once.
  useEffect(() => {
    const text = typed;
    if (!kinds.has("place") || text.length < 2 || mapWaits) {
      setFound([]);
      setSearching("");
      return;
    }
    const controller = new AbortController();
    setSearching("busy");
    const timer = setTimeout(() => {
      searchPlaces(text, position ?? undefined, controller.signal).then((places) => {
        setFound(places.map((place, index) => ({
          ...place, id: `search:${index}:${place.name}`,
          ...(position && typeof place.latitude === "number" && typeof place.longitude === "number"
            ? { distance: Math.round(metres(position, { latitude: place.latitude, longitude: place.longitude })) } : {}),
        })));
        setSearching("");
      }, () => { if (!controller.signal.aborted) setSearching("failed"); });
    }, searchOnTap ? 0 : SEARCH_DELAY_MS);
    return () => { clearTimeout(timer); controller.abort(); };
  }, [typed, mapWaits]);

  const events = source?.events ?? [...demo.events, ...congressEvents];
  const spaces = source?.spaces ?? demo.spaces;
  const sections = useMemo(() => placeSections(query, {
    events, spaces, here: position ?? undefined, city, country, now: source?.now, allow: [...kinds],
    places: typed.length >= 2 ? found : nearby, meId: source?.meId ?? demo.me.id,
  }), [query, events, spaces, position?.latitude, position?.longitude, city, country, found, nearby, allow?.join()]);
  const rows = placeRows(sections);

  function choose(choice: PlaceChoice) {
    onPick(choice);
    onClose();
  }

  async function usePoint(point: GeoPoint) {
    setNaming(true);
    const name = await nameSpot(point).catch(() => "");
    if (!alive.current) return;
    setNaming(false);
    choose({ kind: "place", place: { name: name || t("places.here"), ...point, source: "here" } });
  }

  function onSearchKey(event: KeyboardEvent<HTMLInputElement>) {
    // Enter takes the first row, like the "@" list; the typed words only when nothing else
    // matches and no search is still running.
    if (event.key === "Enter" && rows[0] && !(rows[0] === sections.text && searching === "busy")) {
      event.preventDefault();
      choose(rows[0].choice);
    }
  }

  const section = (key: string, title: string, icon: PlaceRow["icon"] | null, items: PlaceRow[]) => items.length ? (
    <section className="place-chooser-section" aria-labelledby={`${ids}-${key}`} data-section={key} key={key}>
      <h3 id={`${ids}-${key}`}>{icon && <RowIcon icon={icon} />}{title}</h3>
      <ul>{items.map((row) => <li key={row.key}><Row row={row} onPick={choose} /></li>)}</ul>
    </section>
  ) : null;

  const mapCenter = position ?? (typeof city?.latitude === "number" && typeof city.longitude === "number" ? { latitude: city.latitude, longitude: city.longitude } : DEFAULT_CENTER);

  return <BottomSheet className="place-chooser" heading={heading ?? t("places.pickerTitle")} tint="#24707a" onClose={onClose} data-component="PlaceChooser" data-purpose={purpose}>
    <div className="place-chooser-search">
      <label className="place-chooser-field">
        <span className="sr-only">{t("places.pickerSearch")}</span>
        <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" aria-hidden="true"><circle cx="11" cy="11" r="7" /><path d="m20 20-3.5-3.5" /></svg>
        <input type="search" value={query} placeholder={t("places.pickerSearchShort")} enterKeyHint="go" autoComplete="off"
          onChange={(event) => setQuery(event.currentTarget.value)} onKeyDown={onSearchKey} />
      </label>
      {kinds.has("map") && <button type="button" className="place-chooser-map-button" aria-label={t("places.pickerMap")} title={t("places.pickerMap")}
        aria-expanded={map !== false} onClick={() => setMap(map === false ? null : false)}>
        <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="m3 6 6-3 6 3 6-3v15l-6 3-6-3-6 3z" /><path d="M9 3v15M15 6v15" /></svg>
      </button>}
    </div>
    {map !== false ? <div className="place-chooser-map">
      <Suspense fallback={<div className="place-chooser-map-loading" />}>
        <PlaceMap center={mapCenter} pin={map} onPick={setMap} label={t("places.pickerMap")} />
      </Suspense>
      <button type="button" className="button primary" disabled={!map || naming} onClick={() => { if (map) void usePoint(map); }}>{t("places.pickerMapDone")}</button>
    </div> : <div className="place-chooser-list" data-testid="place-chooser-list">
      {section("here", t("places.pickerHereNow"), null, sections.here)}
      {section("events", t("common.events"), "event", sections.events)}
      {section("spaces", t("common.spaces"), "space", sections.spaces)}
      {sections.city && <section className="place-chooser-section" data-section="city"><ul><li><Row row={sections.city} onPick={choose} /></li></ul></section>}
      {sections.country && <section className="place-chooser-section" data-section="country"><ul><li><Row row={sections.country} onPick={choose} /></li></ul></section>}
      {kinds.has("place") && <section className="place-chooser-section" aria-labelledby={`${ids}-places`} data-section="places">
        <h3 id={`${ids}-places`}><RowIcon icon="place" />{t("places.pickerOtherPlaces")}</h3>
        {sections.places.length > 0 && <ul>{sections.places.map((row) => <li key={row.key}><Row row={row} onPick={choose} /></li>)}</ul>}
        {!typed && locating !== "ready" && locating !== "unavailable" &&
          <button type="button" className="place-chooser-near" disabled={locating === "locating"} onClick={() => void locate()}>
            {locating === "locating" ? t("places.pickerSearching") : t("places.pickerNearMe")}
          </button>}
        {mapWaits && typed.length >= 2 && <button type="button" className="place-chooser-near" data-testid="place-chooser-search-map" onClick={() => setAsked(typed)}>
          {t("places.pickerSearchMap", { query: typed })}
        </button>}
        {typed && searching === "busy" && !sections.places.length && <p className="place-chooser-note" role="status">{t("places.pickerSearching")}</p>}
        {typed && searching === "failed" && <p className="place-chooser-note" role="status">{t("places.pickerSearchFailed")}</p>}
      </section>}
      {sections.text && <section className="place-chooser-section" data-section="text"><ul><li><Row row={sections.text} onPick={choose} /></li></ul></section>}
      {typed && !rows.some((row) => row !== sections.text) && !(mapWaits && kinds.has("place")) && !searching && <p className="place-chooser-note" role="status">{t("places.pickerNoMatch", { query: typed })}</p>}
    </div>}
  </BottomSheet>;
}

function Row({ row, onPick }: { row: PlaceRow; onPick: (choice: PlaceChoice) => void }) {
  return <button type="button" className="place-chooser-row" data-key={row.key} data-live={row.live || undefined} onClick={() => onPick(row.choice)}>
    <PlaceThumb row={row} />
    <span className="place-chooser-text">
      <span className="place-chooser-name" dir="auto">{row.name}</span>
      {row.detail && <span className="place-chooser-detail" dir="auto">{row.detail}</span>}
    </span>
    {(row.badge || row.live) && <span className="place-chooser-badge" data-live={row.live || undefined}>
      {[row.live ? t("places.pickerLive") : "", row.badge ?? ""].filter(Boolean).join(" · ")}
    </span>}
  </button>;
}

/** The row's square: the event's or space's picture, else its icon on a tile. */
export function PlaceThumb({ row }: { row: Pick<PlaceRow, "icon" | "image" | "choice"> }) {
  const id = row.choice.kind === "event" || row.choice.kind === "space" ? row.choice.mention.id : "";
  const src = row.image && id ? pictureSrc(`${row.choice.kind}/${id}`, row.image) : undefined;
  return <span className="place-thumb" data-icon={row.icon} aria-hidden="true">
    {src ? <img src={src} alt="" loading="lazy" decoding="async" /> : <RowIcon icon={row.icon} />}
  </span>;
}

export function RowIcon({ icon }: { icon: PlaceRow["icon"] }) {
  if (icon === "event" || icon === "space") return <MentionIcon kind={icon} />;
  return <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    {icon === "country" ? <><circle cx="12" cy="12" r="9" /><path d="M3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18" /></>
      : icon === "city" ? <path d="M3 21V9l5-3v15M8 21V4l8 4v13M16 21v-9l5 2v7M2 21h20" />
      : <><path d="M12 21s7-6.2 7-11.5a7 7 0 0 0-14 0C5 14.8 12 21 12 21Z" /><circle cx="12" cy="9.5" r="2.5" /></>}
  </svg>;
}
