import type { ReactNode } from "react";
import { useStore } from "#lib/store";
import "./ProfileHeader.css";
import { CLOSE_FRIEND_RING, CloseFriendBadge, StarIcon } from "./CloseFriend";
import { contactDisplayName } from "#lib/demo";
import { initials } from "#lib/contact-cards";
import { photoUrl } from "#lib/photo-store";
import type { Person, SavedContact } from "#lib/types";

interface Props {
  /** A SocialHub user (or your own profile)… */
  person?: Person;
  /** …or a manually saved contact. Both get the same header. */
  contact?: SavedContact;
  own?: boolean;
  pending?: boolean;
  onFollow?: () => void;
  onMessage?: () => void;
  onMeet?: () => void;
  onEdit?: () => void;
  onCloseFriend?: () => void;
  /** "You met at …": scroll to the We met here card. */
  onMetAt?: () => void;
}

const icon = (children: ReactNode) => (
  <svg width="24" height="24" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round">
    {children}
  </svg>
);
const icons = {
  follow: icon(
    <>
      <circle cx="9.5" cy="8" r="3.6" />
      <path d="M3 19.5c.7-3.4 3.3-5.3 6.5-5.3s5.8 1.9 6.5 5.3M18.5 7.5v6M15.5 10.5h6" />
    </>,
  ),
  following: icon(
    <>
      <circle cx="9.5" cy="8" r="3.6" fill="currentColor" />
      <path d="M3 19.5c.7-3.4 3.3-5.3 6.5-5.3s5.8 1.9 6.5 5.3M15.6 10.6l2 2 3.9-4.1" />
    </>,
  ),
  message: icon(<path d="M4.5 18.8V6.5A2.5 2.5 0 0 1 7 4h10a2.5 2.5 0 0 1 2.5 2.5v7.2a2.5 2.5 0 0 1-2.5 2.5H8.3z" />),
  met: icon(
    <>
      <circle cx="8" cy="8.3" r="3" />
      <circle cx="16.3" cy="8.3" r="3" />
      <path d="M2.8 19c.5-2.9 2.6-4.6 5.2-4.6 1.3 0 2.5.4 3.4 1.2M12.9 15.6c.9-.8 2.1-1.2 3.4-1.2 2.6 0 4.7 1.7 5.2 4.6" />
    </>,
  ),
  metConfirmed: icon(
    <>
      <circle cx="8" cy="8.3" r="3" fill="currentColor" />
      <circle cx="16.3" cy="8.3" r="3" fill="currentColor" />
      <path d="M2.8 19c.5-2.9 2.6-4.6 5.2-4.6 1.3 0 2.5.4 3.4 1.2M12.9 15.6c.9-.8 2.1-1.2 3.4-1.2 2.6 0 4.7 1.7 5.2 4.6" />
    </>,
  ),
  pending: icon(
    <>
      <circle cx="12" cy="12" r="8.2" />
      <path d="M12 7.6V12l3 2" />
    </>,
  ),
};

/** Icon-only action: the label is the accessible name and the tooltip. */
function Action({ label, pressed, disabled, onClick, children, className = "" }: { label: string; pressed?: boolean; disabled?: boolean; onClick?: () => void; children: ReactNode; className?: string }) {
  return (
    <button
      type="button"
      aria-label={label}
      title={label}
      aria-pressed={pressed}
      disabled={disabled}
      onClick={onClick}
      className={["icon-action", "profile-action", className].filter(Boolean).join(" ")}
      data-component="ProfileHeader"
    >
      {children}
    </button>
  );
}

/**
 * The one profile header: curved header, round photo (close friends get a ring and a star
 * badge), name, where they live, where you met (scrolls to the We met here card), an
 * optional bio (SocialHub users) and icon-only actions.
 */
export default function ProfileHeader(props: Props) {
  useStore();
  const { person, contact, own = false, pending = false, onFollow, onMessage, onMeet, onEdit, onCloseFriend, onMetAt } = props;
  const name = contact ? contactDisplayName(contact) : (person?.name ?? "");
  const photo = contact ? photoUrl(contact.photoId) : person?.avatar;
  const closeFriend = !own && (contact ? contact.closeFriend === true : person?.connected === true && person.closeFriend === true);
  const lives = contact
    ? contact.homeCities?.length
      ? contact.homeCities.join(" · ")
      : ""
    : [person?.homeCity ?? person?.location, person?.country].filter(Boolean).join(", ");
  const metAt = contact ? contact.meetingPlace?.name : person?.connected ? person.meetingPlace?.name : undefined;
  const bio = contact ? "" : person?.tagline;
  // Manual contacts and people you've met can be close friends.
  const canCloseFriend = !own && (!!contact || person?.connected === true);
  const first = name.split(" ")[0];

  return (
    <section data-node-id="144:1577" className={["profile-header", contact ? "contact-header" : ""].filter(Boolean).join(" ")} data-component="ProfileHeader">
      <div aria-hidden="true" className="header-circle" data-component="ProfileHeader"></div>
      <div className="portrait-wrap" data-close-friend={closeFriend || undefined} data-component="ProfileHeader">
        {photo ? (
          <img
            src={photo}
            alt={contact ? `Photo of ${name}` : name}
            width={170}
            height={170}
            className={["portrait", closeFriend ? CLOSE_FRIEND_RING : ""].filter(Boolean).join(" ")}
            data-component="ProfileHeader"
          />
        ) : (
          <span className={["portrait", "initials", closeFriend ? CLOSE_FRIEND_RING : ""].filter(Boolean).join(" ")} aria-hidden="true" data-component="ProfileHeader">
            {initials(name)}
          </span>
        )}
        {person?.connected && !contact ? (
          <span title="Connected in this demo" aria-label="Connected in this demo" className="verified" data-component="ProfileHeader">
            ✓
          </span>
        ) : null}
        {closeFriend ? <CloseFriendBadge size={34} label={`${first} is a close friend`} className="portrait-badge" /> : null}
      </div>
      <h1 id={contact ? "saved-contact-name" : undefined} data-component="ProfileHeader">
        {name}
      </h1>
      {lives ? (
        <p className="lives-in" data-component="ProfileHeader">
          Lives in {lives}
        </p>
      ) : null}
      {metAt ? (
        <p className="met-at-line" data-component="ProfileHeader">
          <button type="button" className="met-at" onClick={onMetAt} data-component="ProfileHeader">
            You met at {metAt}
          </button>
        </p>
      ) : null}
      {bio ? (
        <p className="description" data-component="ProfileHeader">
          {bio}
        </p>
      ) : null}
      <div className={["actions", own ? "own" : ""].filter(Boolean).join(" ")} data-component="ProfileHeader">
        {own ? (
          <button type="button" onClick={onEdit} className="main-action" data-component="ProfileHeader">
            Edit profile
          </button>
        ) : (
          <>
            {person && !contact ? (
              <>
                <Action label={person.following ? "Following" : "Follow"} pressed={person.following} onClick={onFollow}>
                  {person.following ? icons.following : icons.follow}
                </Action>
                <Action label="Message" onClick={onMessage}>
                  {icons.message}
                </Action>
                <Action
                  label={person.connected ? "We’ve met" : pending ? "Request sent" : "We have met"}
                  pressed={person.connected || undefined}
                  disabled={!person.connected && pending}
                  onClick={onMeet}
                >
                  {person.connected ? icons.metConfirmed : pending ? icons.pending : icons.met}
                </Action>
              </>
            ) : null}
            {canCloseFriend ? (
              <Action label="Close friend" pressed={closeFriend} onClick={onCloseFriend} className="close-friend-toggle">
                <StarIcon filled={closeFriend} />
              </Action>
            ) : null}
          </>
        )}
      </div>
    </section>
  );
}
