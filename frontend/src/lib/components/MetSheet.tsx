import { useState } from "react";
import { friendlyError } from "#lib/backend/errors";
import { demo } from "#lib/demo";
import { t } from "#lib/i18n";
import { meetingDetail, meetingPrecision, meetingWhen } from "#lib/meeting-date";
import { metSuggestions, placeFromChoice, samePlaceAs } from "#lib/met-place";
import { usePictureTint } from "#lib/picture-tint";
import { PLACE_PICTURES, placePicture } from "#lib/place-pictures";
import type { MeetingPlace } from "#lib/types";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import Lucide from "./Lucide";
import MeetingDateInput from "./MeetingDateInput";
import MetPicture, { metPhoto } from "./MetPicture";
import PlaceChooser from "./PlaceChooser";
import "./MetSheet.css";

interface Props {
  /** First name of the person; empty while they have none yet, and with `own`. */
  name?: string;
  /** Where you are meeting now (the code screen): for whoever scans your code, so without a date. */
  own?: boolean;
  /** Takes the place away. */
  onRemove?: () => void;
  value?: MeetingPlace | null;
  onSave: (place: MeetingPlace) => Promise<void> | void;
  onClose: () => void;
}

/**
 * "Where you met" (docs/ui/refined, `PopPhMet4`, `S4PhPlace`): the place's picture, when, the last
 * places as tiles, and the place picker behind the search field. Saved only with "Save", for you.
 */
export default function MetSheet({ name = "", own = false, value, onSave, onRemove, onClose }: Props) {
  const [place, setPlace] = useState<MeetingPlace | null>(value ?? null);
  const [date, setDate] = useState(value?.date);
  const [tiles, setTiles] = useState(() => metSuggestions(value));
  const [dating, setDating] = useState(false);
  const [picking, setPicking] = useState<"" | "list" | "map">("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const photo = place ? metPhoto(place) : undefined;
  const mapped = !!place && !photo && typeof place.latitude === "number";
  const tint = usePictureTint(photo, place ? mapped ? "#26383d" : PLACE_PICTURES[placePicture(place.category)].ground : undefined);
  const when = meetingPrecision(date) === "exact" ? meetingDetail(date) : meetingWhen(date)?.text;

  function choose(next: MeetingPlace) {
    setPlace(next);
    if (!tiles.some((tile) => samePlaceAs(tile, next))) setTiles([next, ...tiles].slice(0, 3));
  }
  async function save() {
    if (!place) return;
    setBusy(true);
    setError("");
    try {
      const { date: _old, ...rest } = place;
      await onSave(date ? { ...rest, date } : rest);
      onClose();
    } catch (failure) {
      setError(friendlyError(failure));
      setBusy(false);
    }
  }

  return <>
    <BottomSheet className="met-sheet" heading={place?.name ?? t(own ? "profile.meetingWhere" : "people.metPlaceNone")} onClose={onClose} tint={tint}
      note={own ? t("profile.meetingNote") : !name ? place?.address : place && !photo && place.address ? t("people.metWhereAddress", { name, address: place.address }) : t("people.metWhere", { name })}
      picture={place ? <div className="met-sheet-picture" data-map={mapped || undefined}><MetPicture place={place} disc={72} map /></div> : undefined}
      footer={<>
        {onRemove ? <button type="button" className="met-sheet-remove" onClick={onRemove}>{t("places.remove")}</button> : null}
        <MainButton icon="check" label={t("common.save")} disabled={!place || busy} onClick={() => void save()} />
      </>} data-component="MetSheet">
      <div className="met-sheet-body">
        {own ? null : <button type="button" className="met-sheet-when" aria-expanded={dating} onClick={() => setDating(!dating)}>
          <Lucide name="calendar" size={18} />{when ?? t("people.metWhenAdd")}<Lucide name={dating ? "chevron-up" : "chevron-down"} size={16} />
        </button>}
        {dating ? <MeetingDateInput value={date} onChange={setDate} /> : null}
        {tiles.length ? <ul className="met-sheet-tiles" aria-label={t(own ? "profile.meetingWhere" : "people.metPlaceNone")}>
          {tiles.map((tile) => {
            const on = !!place && samePlaceAs(tile, place);
            return <li key={`${tile.eventId ?? tile.spaceId ?? ""}|${tile.name}`}>
              <button type="button" aria-pressed={on} onClick={() => setPlace(tile)}><span className="met-sheet-tile"><MetPicture place={tile} disc={38} /></span><span>{tile.name}</span></button>
            </li>;
          })}
        </ul> : null}
        <div className="met-sheet-search">
          <button type="button" className="met-sheet-field" onClick={() => setPicking("list")}><Lucide name="search" size={20} />{t("people.metSearchPlace")}</button>
          <button type="button" className="met-sheet-map" aria-label={t("places.pickerMap")} title={t("places.pickerMap")} onClick={() => setPicking("map")}><Lucide name="map" size={20} /></button>
        </div>
        {error ? <p role="alert" className="met-sheet-error">{error}</p> : null}
      </div>
    </BottomSheet>
    <PlaceChooser open={!!picking} startMap={picking === "map"} purpose="met" onClose={() => setPicking("")} onPick={(choice) => choose(placeFromChoice(choice))}
      source={undefined} city={demo.me.location ? { name: demo.me.location, city: demo.me.location, source: "typed" } : undefined} />
  </>;
}
