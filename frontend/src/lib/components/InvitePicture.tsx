import { avatarSrc } from "#lib/media";
import type { Person } from "#lib/types";

/** Up to four faces on a coloured ground, on top of "Invite people". Decorative. */
export default function InvitePicture({ people }: { people: Person[] }) {
  return <div className="invite-picture" aria-hidden="true">{people.slice(0, 4).map((person) => <img key={person.id} src={avatarSrc(person)} alt="" />)}</div>;
}
