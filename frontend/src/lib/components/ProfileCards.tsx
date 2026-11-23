import { forwardRef, useState } from "react";
import { REAL_BACKEND } from "#lib/backend/mode";
import { useStore } from "#lib/store";
import "./ProfileCards.css";
import PlatformIcon, { type IconPlatform } from "./PlatformIcon";
import MapPreview from "./MapPreview";
import { platformInfo } from "#lib/contact-links";
import { mapsHref } from "#lib/places";
import { contactDisplayName } from "#lib/demo";
import type { HomeAddress, MeetingPlace, Person, SavedContact } from "#lib/types";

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

function formatDate(iso: string | undefined) {
  if (!iso) return "";
  return new Intl.DateTimeFormat(undefined, { day: "numeric", month: "long", year: "numeric" }).format(new Date(iso));
}

function AddressCard({ address, name }: { address: HomeAddress; name: string }) {
  const href = mapsHref(address);
  return (
    <section className="profile-card-box" aria-labelledby="home-address-title" data-component="ProfileCards">
      <h2 id="home-address-title" data-component="ProfileCards">
        Home address
      </h2>
      {typeof address.latitude === "number" && typeof address.longitude === "number" ? (
        <MapPreview small zoom={MAP_ZOOM} latitude={address.latitude} longitude={address.longitude} href={href} linkLabel={`Open ${name}'s home address in Maps`} />
      ) : null}
      <p className="met-details" data-component="ProfileCards">
        <a href={href} target={href.startsWith("http") ? "_blank" : undefined} rel="noopener noreferrer" className="address-link" data-component="ProfileCards">
          {address.label}
        </a>
      </p>
    </section>
  );
}

/**
 * The profile's About me cards, shared by saved contacts and SocialHub users. The We met
 * here card takes the ref so "You met at …" can scroll to it.
 */
const ProfileCards = forwardRef<HTMLElement, Props>(function ProfileCards({ contact, person, onEdit, onDelete }, metHere) {
  useStore();
  const [revealed, setRevealed] = useState<string | null>(null);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const name = contact ? contactDisplayName(contact) : (person?.name ?? "");
  const place: MeetingPlace | null | undefined = contact ? contact.meetingPlace : person?.connected ? person.meetingPlace : undefined;
  const address = contact ? contact.homeAddress : person?.closeFriend && person.connected ? person.homeAddress : undefined;
  const channels: { id: string; platform: IconPlatform; label: string; href: string | null; note?: string }[] = contact
    ? [
        ...(contact.accounts ?? []).map((account) => ({ id: account.id, platform: account.platform, label: account.label, href: account.href, note: account.note })),
        ...(contact.phone.trim() ? [{ id: "phone", platform: "phone" as const, label: contact.phone.trim(), href: `tel:${contact.phone.replace(/[^\d+]/g, "")}` }] : []),
        ...(contact.email ? [{ id: "email", platform: "link" as const, label: contact.email, href: `mailto:${contact.email}` }] : []),
      ]
    : [];
  const revealedChannel = channels.find((channel) => channel.id === revealed);

  return (
    <div className="profile-cards" data-component="ProfileCards">
      {contact ? (
        <section className="profile-card-box" aria-labelledby="contact-via-title" data-component="ProfileCards">
          <h2 id="contact-via-title" data-component="ProfileCards">
            You can contact me via
          </h2>
          {channels.length ? (
            <ul className="channels" data-component="ProfileCards">
              {channels.map((channel) => {
                const app = platformInfo[channel.platform as keyof typeof platformInfo]?.name ?? "";
                const label = channel.platform === "phone" ? `Call ${channel.label}` : channel.platform === "link" ? `Open ${channel.label}` : `Open ${app} ${channel.label}`;
                return (
                  <li key={channel.id}>
                    {channel.href ? (
                      <a href={channel.href} rel="noopener noreferrer" aria-label={label} title={channel.label} data-component="ProfileCards">
                        <PlatformIcon platform={channel.platform} />
                      </a>
                    ) : (
                      <button
                        type="button"
                        aria-label={`Show ${app} ${channel.label}`}
                        aria-expanded={revealed === channel.id}
                        onClick={() => setRevealed(revealed === channel.id ? null : channel.id)}
                        data-component="ProfileCards"
                      >
                        <PlatformIcon platform={channel.platform} />
                      </button>
                    )}
                    <small>{channel.label}</small>
                  </li>
                );
              })}
            </ul>
          ) : (
            <p className="empty-note" data-component="ProfileCards">
              No accounts or phone number yet.
            </p>
          )}
          {revealedChannel ? (
            <p role="status" className="channel-value" data-component="ProfileCards">
              {revealedChannel.label}
              {revealedChannel.note ? ` · ${revealedChannel.note}` : ""}
            </p>
          ) : null}
        </section>
      ) : null}
      {contact?.homeCities?.length ? (
        <section className="profile-card-box" aria-labelledby="home-cities-title" data-component="ProfileCards">
          <h2 id="home-cities-title" data-component="ProfileCards">
            Home cities
          </h2>
          <ul className="home-cities" data-component="ProfileCards">
            {contact.homeCities.map((city) => (
              <li key={city}>{city}</li>
            ))}
          </ul>
        </section>
      ) : null}
      {address ? <AddressCard address={address} name={name} /> : null}
      {contact || place ? (
        <section ref={metHere} tabIndex={-1} className="profile-card-box met-here" aria-labelledby="met-here-title" data-component="ProfileCards">
          <h2 id="met-here-title" data-component="ProfileCards">
            We met here
          </h2>
          {place ? (
            <>
              {typeof place.latitude === "number" && typeof place.longitude === "number" ? (
                <MapPreview
                  zoom={MAP_ZOOM}
                  latitude={place.latitude}
                  longitude={place.longitude}
                  label={place.name}
                  href={mapsHref({ label: [place.name, place.address, place.city].filter(Boolean).join(", "), latitude: place.latitude, longitude: place.longitude })}
                  linkLabel={`Open ${place.name} in Maps`}
                />
              ) : (
                <p className="met-name" data-component="ProfileCards">
                  {place.name}
                </p>
              )}
              <p className="met-details" data-component="ProfileCards">
                {[place.address, place.city && place.country ? `${place.city}, ${place.country}` : place.city].filter(Boolean).join(" · ")}
                {(place.address || place.city) && contact?.addedAt ? <br /> : null}
                {contact?.addedAt ? `Added ${formatDate(contact.addedAt)}` : null}
              </p>
            </>
          ) : (
            <p className="empty-note" data-component="ProfileCards">
              Not recorded{contact?.addedAt ? ` · added ${formatDate(contact.addedAt)}` : ""}.
            </p>
          )}
        </section>
      ) : null}
      {contact?.notes ? (
        <p className="contact-notes" data-component="ProfileCards">
          {contact.notes}
        </p>
      ) : null}
      {contact ? (
        <>
          <div className="contact-actions" data-component="ProfileCards">
            <button type="button" className="edit" onClick={onEdit} data-component="ProfileCards">
              Edit contact
            </button>
            {confirmDelete ? (
              <>
                <button type="button" className="delete" onClick={onDelete} data-component="ProfileCards">
                  Delete {name}
                </button>
                <button type="button" className="text-action" onClick={() => setConfirmDelete(false)} data-component="ProfileCards">
                  Keep contact
                </button>
              </>
            ) : (
              <button type="button" className="text-action" onClick={() => setConfirmDelete(true)} data-component="ProfileCards">
                Delete contact
              </button>
            )}
          </div>
          <p className="demo-note" data-component="ProfileCards">
            {REAL_BACKEND ? "Saved to your account, end-to-end encrypted." : "Saved only in this browser."}
          </p>
        </>
      ) : null}
    </div>
  );
});
export default ProfileCards;
