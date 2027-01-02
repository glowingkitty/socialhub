import { t } from "#lib/i18n";
import { meetingDetail } from "#lib/meeting-date";
import MapPreview from "./MapPreview";
import { forwardRef, useState, type Ref } from "react";
import { REAL_BACKEND } from "#lib/backend/mode";
import { useStore } from "#lib/store";
import { metPlaceOf } from "#lib/met-place";
import { REFINED } from "#lib/refined";
import "./ProfileCards.css";
import { type ProfileGlyph } from "./ProfileGlyphs";
import SectionHeader from "./SectionHeader";
import PrivateMessengers from "./PrivateMessengers";
import { mapsHref } from "#lib/places";
import { sharedProfileAddress } from "#lib/people-map";
import { contactDisplayName, demo } from "#lib/demo";
import { metTarget } from "#lib/met-default";
import { goto } from "#lib/router";
import { sectionHref } from "#lib/navigation";
import { formatDate } from "#lib/i18n/format";
import type { MeetingPlace, Person, SavedContact } from "#lib/types";

/** Small profile maps show the neighbourhood around the place, not just the street. */
export const MAP_ZOOM = 14;

interface Props {
  /** A saved contact: every card (contact via, home cities, address, We met here, notes, edit/delete). */
  contact?: SavedContact;
  /** A SocialHub user: their shared home address (close friends) and where you met. */
  person?: Person;
  onEdit?: () => void;
  onDelete?: () => void;
}


/** "Last contact on Signal: 2026-11-17" (saved by the import in canonical English) with the date in the UI locale. */
const LAST_CONTACT = /^Last contact on Signal: (\d{4})-(\d{2})-(\d{2})$/gm; // i18n-ignore: canonical saved text
export const localizedNotes = (notes: string) =>
  notes.replace(LAST_CONTACT, (_all, y: string, m: string, d: string) =>
    t("addContact.importNote", { date: formatDate(new Date(Number(y), Number(m) - 1, Number(d)), { dateStyle: "long" }) }));

const RowTitle = ({ id, glyph, children }: { id?: string; glyph: ProfileGlyph; children: string }) => (
  <SectionHeader id={id} glyph={glyph}>{children}</SectionHeader>
);

const PencilIcon = () => (
  <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="M4 20h4L19 9a2.8 2.8 0 0 0-4-4L4 16v4Z" /><path d="m13.5 6.5 4 4" />
  </svg>
);
const TrashIcon = () => (
  <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6" />
  </svg>
);

/**
 * The profile's About me cards, shared by saved contacts and SocialHub users. The We met
 * here card takes the ref so "You met at …" can scroll to it.
 */
const ProfileCards = forwardRef<HTMLElement, Props>(function ProfileCards({ contact, person, onEdit, onDelete }, metHere) {
  useStore();
  const [confirmDelete, setConfirmDelete] = useState(false);
  const name = contact ? contactDisplayName(contact) : (person?.name ?? "");
  const place: MeetingPlace | null | undefined = contact ? contact.meetingPlace : person?.connected ? REFINED ? metPlaceOf(person) : person.meetingPlace : undefined;
  // A profile address only when its owner shares it with you (close friends, or everyone they've met).
  const address = contact ? contact.homeAddress : person ? sharedProfileAddress(person) : undefined;

  // A person's city is the "From …" line above; contacts list their home cities here.
  const cities = contact?.homeCities ?? [];
  const placeLine = place ? [place.name, place.address, place.city && place.country ? `${place.city}, ${place.country}` : place.city].filter(Boolean).join(" · ") : "";
  const placeHref = place ? mapsHref({ label: [place.name, place.address, place.city].filter(Boolean).join(", "), latitude: place.latitude, longitude: place.longitude }) : "";
  const addressHref = address ? mapsHref(address) : "";
  // "Met at 40C3" / "Met at xHain": the event or space page, when this device lists it.
  const target = metTarget(place, demo.events, demo.spaces);
  const targetHref = target ? sectionHref(target.kind === "event" ? "events" : "spaces", { preservePanel: false, query: { panel: `${target.kind}:${target.id}` } }) : "";

  return (
    <div className="profile-cards" data-component="ProfileCards">
      {contact ? <PrivateMessengers contact={contact} /> : null}
      <ul className="about-rows" data-component="ProfileCards">
        {cities.length ? (
          <li data-component="ProfileCards">
            <RowTitle id="home-cities-title" glyph="home">{t("people.homeCities")}</RowTitle>
            <span className="row-value">{cities.join(" · ")}</span>
          </li>
        ) : null}
        {address ? (
          <li data-component="ProfileCards">
            <RowTitle id="home-address-title" glyph="home">{t("people.homeAddress")}</RowTitle>
            <a className="row-value address-link" href={addressHref} target={addressHref.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer"
              title={t("people.a11yOpenHomeAddress", { name })}>{address.label}</a>
          </li>
        ) : null}
        {contact?.birthday ? (
          <li data-component="ProfileCards">
            <RowTitle id="birthday-title" glyph="cake">{t("addContact.birthdayLabel")}</RowTitle>
            <span className="row-value">{formatDate(new Date(contact.birthday.y ?? 2000, contact.birthday.m - 1, contact.birthday.d), contact.birthday.y ? { dateStyle: "long" } : { month: "long", day: "numeric" })}</span>
          </li>
        ) : null}
        {contact || place ? (
          <li ref={metHere as Ref<HTMLLIElement>} tabIndex={-1} className="met-here" data-component="ProfileCards">
            <RowTitle id="met-here-title" glyph="pin">{t("people.weMetHere")}</RowTitle>
            {place ? (
              <>
                {place.date && meetingDetail(place.date) ? <time className="row-value" dateTime={place.date}>{meetingDetail(place.date)}</time> : null}
                <a className="row-value" href={placeHref} target={placeHref.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer"
                  aria-label={t("people.a11yOpenInMaps", { place: place.name })}>{placeLine}</a>
                {target ? (
                  <a className="row-value met-target" href={targetHref} data-testid="met-target"
                    onClick={(event) => { event.preventDefault(); goto(targetHref); }}>
                    {t(target.kind === "event" ? "places.metOpenEvent" : "places.metOpenSpace")}
                  </a>
                ) : null}
                <MapPreview latitude={place.latitude} longitude={place.longitude} zoom={MAP_ZOOM} small href={placeHref}
                  linkLabel={t("people.a11yOpenMapOf", { place: place.name })} />
              </>
            ) : (
              <span className="row-value empty-note">{t("people.notRecorded")}</span>
            )}
          </li>
        ) : null}
      </ul>
      {contact?.notes ? (
        <ul className="about-rows" data-component="ProfileCards">
          <li data-component="ProfileCards">
            <RowTitle id="notes-title" glyph="notes">{t("people.notes")}</RowTitle>
            <p className="contact-notes row-value" aria-labelledby="notes-title" data-component="ProfileCards">
              {localizedNotes(contact.notes)}
            </p>
          </li>
        </ul>
      ) : null}
      {contact ? (
        <>
          <div className="contact-actions" data-component="ProfileCards">
            {onEdit ? <button type="button" className="icon-action edit" onClick={onEdit} aria-label={t("people.editContact")} title={t("people.editContact")} data-component="ProfileCards">
              <PencilIcon />
            </button> : null}
            {confirmDelete ? (
              <>
                <button type="button" className="delete" onClick={onDelete} data-component="ProfileCards">
                  {t("people.deleteName", { name })}
                </button>
                <button type="button" className="text-action" onClick={() => setConfirmDelete(false)} data-component="ProfileCards">
                  {t("people.keepContact")}
                </button>
              </>
            ) : (
              <button type="button" className="icon-action trash" onClick={() => setConfirmDelete(true)} aria-label={t("people.deleteContact")} title={t("people.deleteContact")} data-component="ProfileCards">
                <TrashIcon />
              </button>
            )}
          </div>
          <p className="demo-note" data-component="ProfileCards">
            {REAL_BACKEND ? t("people.encryptedBetweenDevices") : t("people.contactSavedBrowser")}
          </p>
        </>
      ) : null}
    </div>
  );
});
export default ProfileCards;
