import { t } from "#lib/i18n";
import { meetingDetail } from "#lib/meeting-date";
import MapPreview from "./MapPreview";
import { forwardRef, useState, type Ref } from "react";
import { REAL_BACKEND } from "#lib/backend/mode";
import { useStore } from "#lib/store";
import "./ProfileCards.css";
import PrivateMessengers from "./PrivateMessengers";
import { mapsHref } from "#lib/places";
import { sharedProfileAddress } from "#lib/people-map";
import { contactDisplayName } from "#lib/demo";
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


/**
 * The profile's About me cards, shared by saved contacts and SocialHub users. The We met
 * here card takes the ref so "You met at …" can scroll to it.
 */
const ProfileCards = forwardRef<HTMLElement, Props>(function ProfileCards({ contact, person, onEdit, onDelete }, metHere) {
  useStore();
  const [confirmDelete, setConfirmDelete] = useState(false);
  const name = contact ? contactDisplayName(contact) : (person?.name ?? "");
  const place: MeetingPlace | null | undefined = contact ? contact.meetingPlace : person?.connected ? person.meetingPlace : undefined;
  // A profile address only when its owner shares it with you (close friends, or everyone they've met).
  const address = contact ? contact.homeAddress : person ? sharedProfileAddress(person) : undefined;

  // A person's city is the "From …" line above; contacts list their home cities here.
  const cities = contact?.homeCities ?? [];
  const placeLine = place ? [place.name, place.address, place.city && place.country ? `${place.city}, ${place.country}` : place.city].filter(Boolean).join(" · ") : "";
  const placeHref = place ? mapsHref({ label: [place.name, place.address, place.city].filter(Boolean).join(", "), latitude: place.latitude, longitude: place.longitude }) : "";
  const addressHref = address ? mapsHref(address) : "";

  return (
    <div className="profile-cards" data-component="ProfileCards">
      {contact ? <PrivateMessengers contact={contact} /> : null}
      <ul className="about-rows" data-component="ProfileCards">
        {cities.length ? (
          <li data-component="ProfileCards">
            <h3 className="row-label" id="home-cities-title">{t("people.homeCities")}</h3>
            <span className="row-value">{cities.join(" · ")}</span>
          </li>
        ) : null}
        {address ? (
          <li data-component="ProfileCards">
            <h3 className="row-label" id="home-address-title">{t("people.homeAddress")}</h3>
            <a className="row-value address-link" href={addressHref} target={addressHref.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer"
              title={t("people.a11yOpenHomeAddress", { name })}>{address.label}</a>
          </li>
        ) : null}
        {contact || place ? (
          <li ref={metHere as Ref<HTMLLIElement>} tabIndex={-1} className="met-here" data-component="ProfileCards">
            <h3 className="row-label" id="met-here-title">{t("people.weMetHere")}</h3>
            {place ? (
              <>
                {place.date && meetingDetail(place.date) ? <time className="row-value" dateTime={place.date}>{meetingDetail(place.date)}</time> : null}
                <a className="row-value" href={placeHref} target={placeHref.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer"
                  aria-label={t("people.a11yOpenInMaps", { place: place.name })}>{placeLine}</a>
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
        <p className="contact-notes" data-component="ProfileCards">
          {contact.notes}
        </p>
      ) : null}
      {contact ? (
        <>
          <div className="contact-actions" data-component="ProfileCards">
            <button type="button" className="edit" onClick={onEdit} data-component="ProfileCards">
              {t("people.editContact")}
            </button>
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
              <button type="button" className="text-action" onClick={() => setConfirmDelete(true)} data-component="ProfileCards">
                {t("people.deleteContact")}
              </button>
            )}
          </div>
          <p className="demo-note" data-component="ProfileCards">
            {REAL_BACKEND ? t("people.contactSavedEncrypted") : t("people.contactSavedBrowser")}
          </p>
        </>
      ) : null}
    </div>
  );
});
export default ProfileCards;
