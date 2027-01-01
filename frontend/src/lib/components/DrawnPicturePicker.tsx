/**
 * The picture step without a photo, for Lockdown mode (docs/specs/drawn-pictures.md, screens
 * approved by Marco on 1 Jan 2027): an animal or a thing, or a drawn person. The app offers an
 * animal or a thing by itself; a person is only ever the one somebody tapped.
 * Native: DrawnPicturePicker.swift.
 */
import { useLayoutEffect, useRef, useState } from "react";
import { t, useLanguage } from "#lib/i18n";
import {
  PEOPLE_CHOICES, THING_CHOICES, chosenTitle, drawnPictureName, drawnPictureSrc, fourOf, shuffled, useLabel,
  type DrawnPerson, type DrawnPicture,
} from "#lib/drawn-pictures/drawn-picture";
import DrawnPictureTop from "./DrawnPictureTop";
import DrawnPersonEditor from "./DrawnPersonEditor";
import Lucide from "./Lucide";
import "./DrawnPicturePicker.css";

export interface DrawnPicturePickerProps {
  /** What is saved now (changing it later in the profile). */
  saved?: DrawnPicture | null;
  /** The person just met, who will see it; nobody in the profile. */
  seenBy?: string;
  /** Lockdown is not on yet: say that using a drawing turns it on. */
  turnsOnLockdown?: boolean;
  onLockdownInfo?: () => void;
  busy?: boolean;
  /** Saving failed. */
  failed?: boolean;
  onUse: (picture: DrawnPicture) => void;
  /** Back to the normal way, with a picture of the face and without Lockdown. */
  onAddPicture: () => void;
  /** The order the drawings are offered in (previews and tests). */
  order?: { things: DrawnPicture[]; people: DrawnPicture[] };
}
type Tab = "things" | "people";

const same = (a: DrawnPicture | null, b: DrawnPicture) => JSON.stringify(a) === JSON.stringify(b);

export default function DrawnPicturePicker({ saved = null, seenBy, turnsOnLockdown, onLockdownInfo, busy, failed, onUse, onAddPicture, order }: DrawnPicturePickerProps) {
  useLanguage();
  const [offers] = useState(() => order ?? { things: shuffled(THING_CHOICES), people: shuffled(PEOPLE_CHOICES) });
  const savedPerson = saved && "person" in saved ? saved : null;
  const savedThing = saved && !savedPerson ? saved : null;
  const [tab, setTab] = useState<Tab>(savedPerson ? "people" : "things");
  const [pages, setPages] = useState({ things: 0, people: 0 });
  // An animal or a thing is offered; a person never is.
  const [chosen, setChosen] = useState<Record<Tab, DrawnPicture | null>>({ things: savedThing ?? offers.things[0], people: savedPerson });
  const [editing, setEditing] = useState(false);
  const change = useRef<HTMLButtonElement>(null);
  const edited = useRef(false);
  useLayoutEffect(() => {
    if (!editing && edited.current) change.current?.focus();
    edited.current = editing;
  }, [editing]);

  const picture = chosen[tab];
  const choose = (next: DrawnPicture) => setChosen((now) => ({ ...now, [tab]: next }));
  if (editing && picture && "person" in picture)
    return <DrawnPersonEditor person={picture.person} onDone={(person: DrawnPerson) => { choose({ person }); setEditing(false); }} />;

  const people = tab === "people";
  return <section className="drawn-picker" data-component="DrawnPicturePicker" data-tab={tab} aria-busy={busy || undefined}>
    <DrawnPictureTop picture={picture} />
    <div className="drawn-words" aria-live="polite">
      <h2>{picture ? chosenTitle(picture) : t("drawings.peopleTitle")}</h2>
      <p>{people ? t("drawings.peopleNote") : seenBy ? t("drawings.seenBy", { name: seenBy }) : t("drawings.seenByPeople")}</p>
    </div>
    <div className="drawn-body">
      <div className="drawn-tabs" role="group" aria-label={t("drawings.kinds")}>
        {(["things", "people"] as const).map((kind) => <button key={kind} type="button" aria-pressed={tab === kind} disabled={busy} onClick={() => setTab(kind)}>
          {kind === "things" ? t("drawings.tabThings") : t("drawings.tabPeople")}</button>)}
      </div>
      <div className="drawn-four" data-testid="drawn-four">
        {fourOf(offers[tab], pages[tab]).map((offer) => <button key={JSON.stringify(offer)} type="button" aria-label={drawnPictureName(offer)} aria-pressed={same(picture, offer)} disabled={busy} onClick={() => choose(offer)}>
          <img src={drawnPictureSrc(offer)} alt="" /></button>)}
      </div>
      <div className="drawn-more">
        <button type="button" disabled={busy} onClick={() => setPages((now) => ({ ...now, [tab]: now[tab] + 1 }))}><Lucide name="shuffle" size={19} />{t("drawings.showOthers")}</button>
        {people ? <button ref={change} type="button" disabled={busy || !picture} onClick={() => setEditing(true)}><Lucide name="palette" size={19} />{t("drawings.changeIt")}</button> : null}
      </div>
      {turnsOnLockdown ? <button type="button" className="drawn-lockdown" disabled={busy} onClick={onLockdownInfo}>
        <Lucide name="shield" size={24} /><span><b>{t("drawings.lockdownTitle")}</b><small>{t("drawings.lockdownNote")}</small></span><Lucide name="chevron-right" size={20} />
      </button> : null}
    </div>
    <div className="drawn-foot">
      {failed ? <p className="drawn-failed" role="alert">{t("drawings.saveFailed")}</p> : null}
      <button type="button" className="drawn-main" disabled={busy || !picture} onClick={() => picture && onUse(picture)} data-testid="drawn-use"><Lucide name="shield" size={21} />{picture ? useLabel(picture) : t("drawings.useThis")}</button>
      <button type="button" className="drawn-photo" disabled={busy} onClick={onAddPicture}><Lucide name="camera" size={20} />{t("drawings.addPicture")}</button>
    </div>
  </section>;
}
