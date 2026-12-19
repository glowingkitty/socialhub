import { useState, type FormEvent } from "react";
import BottomSheet from "./BottomSheet";
import { friendlyError } from "#lib/backend/errors";
import type { SpaceDraft } from "#lib/backend/types";
import { notify } from "#lib/demo";
import { t } from "#lib/i18n";
import type { OwnInterest } from "#lib/interests";
import { searchPlaces } from "#lib/places";
import type { MeetingPlace, SpaceItem } from "#lib/types";
import InterestPicker from "./InterestPicker";
import "./SpaceComposer.css";

interface Props {
  space?: SpaceItem;
  onClose: () => void;
  onSave: (draft: SpaceDraft) => Promise<unknown>;
  /** Creating a space for an event: its address must be confirmed on the map (a real place). */
  requirePoint?: boolean;
  lookup?: typeof searchPlaces;
}

export default function SpaceComposer({ space, onClose, onSave, requirePoint, lookup = searchPlaces }: Props) {
  const heading = t(space ? "spaces.editSpace" : "shell.addSpace");
  const [draftId] = useState(() => space ? undefined : crypto.randomUUID());
  const [title, setTitle] = useState(space?.title ?? "");
  const [address, setAddress] = useState(space?.address ?? "");
  const [city, setCity] = useState(space?.city ?? "");
  const [description, setDescription] = useState(space?.description ?? "");
  const [category, setCategory] = useState(space?.category ?? "");
  const [hours, setHours] = useState(space?.hours ?? "");
  const [otherPlaces, setOtherPlaces] = useState("");
  const [interests, setInterests] = useState<OwnInterest[]>(
    () => (space?.interests ?? []).map((key) => ({ key, visibility: "public" })),
  );
  const [point, setPoint] = useState(space?.latitude !== undefined && space.longitude !== undefined
    ? { latitude: space.latitude, longitude: space.longitude } : undefined);
  const [found, setFound] = useState<{ query: string; places: MeetingPlace[] }>();
  const [searching, setSearching] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");

  async function find() {
    const query = address.trim();
    if (query.length < 3 || searching) return;
    setFound(undefined);
    setSearching(true);
    try {
      setFound({ query, places: await lookup(query) });
    } catch {
      setFound({ query, places: [] });
    } finally {
      setSearching(false);
    }
  }

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (saving || !title.trim() || !address.trim() || (requirePoint && !point)) return;
    const places = [...new Set(otherPlaces.split("\n").map((line) => line.trim()).filter(Boolean))].slice(0, 9);
    setSaving(true);
    setError("");
    try {
      await onSave({
        ...(draftId ? { id: draftId } : {}),
        title: title.trim(), address: address.trim(), city: city.trim(), description: description.trim(),
        category: category.trim(), hours: hours.trim(), interests: interests.map(({ key }) => key),
        ...(point ? { lat_e6: Math.round(point.latitude * 1e6), lon_e6: Math.round(point.longitude * 1e6) } : {}),
        ...(!space && places.length ? { meeting_places: places.map((address) => ({ address })) } : {}),
      });
      notify(t(space ? "spaces.spaceUpdated" : "shell.spaceAdded"));
      onClose();
    } catch (failure) {
      setError(friendlyError(failure));
    } finally {
      setSaving(false);
    }
  }

  return (
    <BottomSheet className="space-composer modal" aria-label={heading} onClose={() => { if (!saving) onClose(); }}>
      <button type="button" className="close" disabled={saving} aria-label={t("a11y.closeNewItem")} onClick={onClose}>×</button>
      <h2>{heading}</h2>
      <form className="space-form" onSubmit={(event) => { event.stopPropagation(); void save(event); }}>
        <label>{t("shell.spaceName")}<input required maxLength={120} value={title} onChange={(event) => setTitle(event.target.value)} /></label>
        <div className="space-location">
          <label>{t("shell.location")}<input type="search" required maxLength={300} value={address} onChange={(event) => {
            setAddress(event.target.value);
            setPoint(undefined);
            setFound(undefined);
          }} onKeyDown={(event) => {
            if (event.key !== "Enter") return;
            event.preventDefault();
            void find();
          }} /></label>
          <button type="button" className="button outline" disabled={searching || address.trim().length < 3} onClick={() => void find()}>
            {t(searching ? "events.searching" : "events.findOnMap")}
          </button>
          {found?.query === address.trim() && (found.places.length
            ? <ul className="space-place-results">{found.places.slice(0, 5).map((place, index) => {
              const label = [...new Set([place.name, place.address, place.city].filter(Boolean))].join(", ");
              return <li key={index}><button type="button" className="button outline" onClick={() => {
                setAddress(label);
                if (place.city) setCity(place.city);
                setPoint(place.latitude !== undefined && place.longitude !== undefined ? { latitude: place.latitude, longitude: place.longitude } : undefined);
                setFound(undefined);
              }}>{label}</button></li>;
            })}</ul>
            : <small role="status">{t("events.nothingFound")}</small>)}
        </div>
        {!space && <label>{t("spaces.otherMeetingPlaces")}<textarea rows={2} placeholder={t("spaces.addressPerLine")} maxLength={2700} value={otherPlaces}
          onChange={(event) => setOtherPlaces(event.target.value)} /></label>}
        <label>{t("shell.city")}<input maxLength={120} value={city} onChange={(event) => setCity(event.target.value)} /></label>
        <label>{t("shell.category")}<input maxLength={80} value={category} onChange={(event) => setCategory(event.target.value)} /></label>
        <label>{t("shell.hours")}<input maxLength={200} value={hours} onChange={(event) => setHours(event.target.value)} /></label>
        <label>{t("shell.description")}<textarea maxLength={4000} value={description} onChange={(event) => setDescription(event.target.value)} /></label>
        <fieldset className="space-interests">
          <legend>{t("shell.interestsOptional")}</legend>
          <InterestPicker mode="gathering" value={interests} onChange={setInterests} />
        </fieldset>
        {error && <p role="alert">{error}</p>}
        {requirePoint && !point ? <small className="item-hint" role="status">{t("events.spaceNeedsMapPoint")}</small> : null}
        <button className="button primary" disabled={saving || !title.trim() || !address.trim() || (requirePoint && !point)}>
          {saving ? t("events.saving") : space ? t("events.saveChanges") : heading}
        </button>
      </form>
    </BottomSheet>
  );
}
