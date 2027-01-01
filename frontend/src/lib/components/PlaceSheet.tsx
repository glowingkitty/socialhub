import { useEffect, useRef, useState } from "react";
import { friendlyError } from "#lib/backend/errors";
import { t } from "#lib/i18n";
import { placeFromChoice, samePlaceAs } from "#lib/met-place";
import { nearestOf, nearPlaces, type NearPlace } from "#lib/near-places";
import { usePictureTint } from "#lib/picture-tint";
import { distanceLabel, type PlaceChoiceKind } from "#lib/place-choices";
import { PLACE_PICTURES, placePicture } from "#lib/place-pictures";
import { demo } from "#lib/demo";
import { currentPosition, knownCity, locationGranted } from "#lib/places";
import type { GeoPoint, MeetingPlace } from "#lib/types";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import Lucide, { type LucideName } from "./Lucide";
import MetPicture, { metPhoto } from "./MetPicture";
import PlaceChooser, { type PlaceChooserPurpose } from "./PlaceChooser";
import "./MetSheet.css";
import "./PlaceSheet.css";

interface Props {
  /** The question, as long as no place is chosen. */
  heading: string;
  value?: MeetingPlace | null;
  /** The one button; nothing is sent or saved without it. */
  action: { icon: LucideName; label: string };
  /** Keep the question under the place's name, where the button alone doesn't say what for. */
  ask?: boolean;
  /** Quiet second way out (after a scan: "Skip"). */
  skip?: string;
  purpose: PlaceChooserPurpose;
  /** `ask`: the person just asked for a place, so the position may be asked for. `granted`: only when already allowed. `never`: the place comes from the other person. */
  locate: "ask" | "granted" | "never";
  onDone: (place: MeetingPlace) => Promise<void> | void;
  onClose: () => void;
  /** Said when `onDone` fails. */
  failed?: string;
  /** Where the map opens without your position (default: your city). */
  around?: GeoPoint;
  /** Previews: these instead of a look around. */
  near?: NearPlace[];
}

const KINDS: readonly PlaceChoiceKind[] = ["event", "space", "place", "map", "text"];

/**
 * One place, chosen like "Where you met" (docs/ui/refined, `S4PhPlace`, `PhShPlace`): the place on
 * top with its picture or map, three places near by, one search field, one button. The nearest
 * place is chosen to begin with. Used for a place in a chat and after a scan.
 */
export default function PlaceSheet({ heading, value, action, ask, skip, purpose, locate, onDone, onClose, failed, around, near }: Props) {
  const [place, setPlace] = useState<MeetingPlace | null>(value ?? nearestOf(near ?? [])?.place ?? null);
  const [tiles, setTiles] = useState<NearPlace[]>(near ?? []);
  const [looking, setLooking] = useState<"" | "busy" | "failed">("");
  const [picking, setPicking] = useState<"" | "list" | "map">("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const touched = useRef(!!value);
  const alive = useRef(true);
  useEffect(() => { alive.current = true; return () => { alive.current = false; }; }, []);
  // A default that arrives after the sheet opened (met-default.ts), as long as nothing was tapped.
  useEffect(() => { if (value && !place) { touched.current = true; setPlace(value); } }, [value]);

  async function look() {
    setLooking("busy");
    try {
      const { coords } = await currentPosition();
      const here = { latitude: coords.latitude, longitude: coords.longitude };
      const found = await nearPlaces(here);
      if (!alive.current) return;
      setTiles(found);
      // Nothing with a name here: the spot itself can be shared.
      if (!touched.current) setPlace(nearestOf(found)?.place ?? { name: t("places.here"), ...here, source: "here" });
      setLooking("");
    } catch {
      if (alive.current) setLooking("failed");
    }
  }
  useEffect(() => {
    if (near) return;
    if (locate === "ask") void look();
    else if (locate === "granted") void locationGranted().then((granted) => { if (granted && alive.current) void look(); });
  }, []);

  const choose = (next: MeetingPlace) => { touched.current = true; setPlace(next); setError(""); };
  async function done() {
    if (!place || busy) return;
    setBusy(true);
    setError("");
    try {
      await onDone(place);
    } catch (failure) {
      if (alive.current) setError(friendlyError(failure, failed));
    } finally {
      if (alive.current) setBusy(false);
    }
  }

  const start = around ?? knownCity(demo.me.currentCity ?? demo.me.homeCity ?? demo.me.location);
  const photo = place ? metPhoto(place) : undefined;
  const mapped = !!place && !photo && typeof place.latitude === "number";
  const tint = usePictureTint(photo, place ? mapped ? "#26383d" : PLACE_PICTURES[placePicture(place.category)].ground : undefined);
  const distance = place && tiles.find((tile) => samePlaceAs(tile.place, place))?.distance;
  const note = place ? [ask ? heading : "", place.address ?? place.city, typeof distance === "number" ? distanceLabel(distance) : ""].filter(Boolean).join(" · ") : undefined;

  return <>
    <BottomSheet className="met-sheet place-sheet" heading={place ? <><span className="sr-only">{heading} </span>{place.name}</> : heading} note={note || undefined} tint={tint} onClose={onClose} closeDisabled={busy}
      picture={place ? <div className="met-sheet-picture" data-map={mapped || undefined}><MetPicture place={place} disc={84} map /></div> : undefined}
      footer={<MainButton icon={action.icon} label={action.label} disabled={!place || busy} onClick={() => void done()} />} data-component="PlaceSheet">
      <div className="met-sheet-body">
        {tiles.length ? <ul className="met-sheet-tiles place-sheet-tiles" aria-label={t("places.nearby")}>
          {tiles.map(({ place: tile, distance }) => <li key={`${tile.eventId ?? tile.spaceId ?? tile.osmId ?? ""}|${tile.name}`}>
            <button type="button" aria-pressed={!!place && samePlaceAs(tile, place)} disabled={busy} onClick={() => choose(tile)}>
              <span className="met-sheet-tile"><MetPicture place={tile} disc={44} /></span>
              <span className="place-sheet-name" dir="auto">{tile.name}</span>
              <span className="place-sheet-distance">{distanceLabel(distance)}</span>
            </button>
          </li>)}
        </ul> : looking === "busy" ? <p className="place-sheet-note" role="status">{t("places.locating")}</p>
          : <button type="button" className="met-sheet-when" onClick={() => void look()}><Lucide name="map-pin" size={18} />{t("places.pickerNearMe")}</button>}
        <div className="met-sheet-search">
          <button type="button" className="met-sheet-field" disabled={busy} onClick={() => setPicking("list")}><Lucide name="search" size={20} />{t("people.metSearchPlace")}</button>
          <button type="button" className="met-sheet-map" disabled={busy} aria-label={t("places.pickerMap")} title={t("places.pickerMap")} onClick={() => setPicking("map")}><Lucide name="map" size={20} /></button>
        </div>
        {skip ? <button type="button" className="place-sheet-skip" disabled={busy} onClick={onClose}>{skip}</button> : null}
        {error ? <p role="alert" className="met-sheet-error">{error}</p> : null}
      </div>
    </BottomSheet>
    <PlaceChooser open={!!picking} startMap={picking === "map"} purpose={purpose} allow={KINDS} city={start && { name: "", ...start, source: "typed" }} onClose={() => setPicking("")} onPick={(choice) => choose(placeFromChoice(choice))} />
  </>;
}
