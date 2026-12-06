/**
 * Share a profile (owner, 5 Dec 2026): on the profile of a signed-up SocialHub user with a PUBLIC
 * profile, Share (left of Message) gives a link and a QR code to that public profile, and the
 * system share sheet. The link carries only the account id: never keys, private data or the
 * in-person "we've met" QR token. Anyone opening it sees the public profile (`/public/people/{id}`)
 * and can send a message request if that person allows them. Profiles without a public profile,
 * guests and manually saved contacts have no Share. Apple: `ProfileShare` in SocialHubKit.
 *
 * `/u/<account id>`; demo people (no account) use `/u/~<id>`.
 */
import { ACCOUNT_PREFIX, directoryPerson, publicPersonFetch } from "./public-directory";
import { demo } from "./demo";
import { openPanel } from "./panels";
import { observable } from "./store";
import type { Person } from "./types";
import { profileSharePath } from "./profile-share-route";
import { clearProfileLink, inspectProfileLink, profileLink, profileLinkProblem, setLinkOwner } from "./profile-link";

export { profileSharePath };

/** Whether this person's profile can be shared: a SocialHub user with a public profile. */
export function canShareProfile(person: Person | undefined, viewerIsGuest = false): boolean {
  if (!person || viewerIsGuest || person.dummy || person.id === "me") return false;
  if (person.id.startsWith(ACCOUNT_PREFIX)) return person.publicDirectory === true;
  // Demo: the sample SocialHub users (their own fixtures; saved contacts are never a Person).
  return !!person.handle && !person.id.startsWith("contact");
}

/** The public link: `https://…/u/<id>`. */
export function profileShareUrl(person: Pick<Person, "id">, origin = location.origin): string {
  const id = person.id.startsWith(ACCOUNT_PREFIX) ? person.id.slice(ACCOUNT_PREFIX.length) : `~${person.id}`;
  return new URL(`/u/${encodeURIComponent(id)}`, origin).href;
}

export const profileVisit = observable({
  phase: "none" as "none" | "loading" | "ready" | "missing",
  /** Why a profile link didn't open (shown instead of "This profile isn't available."). */
  problem: "",
});
let started = false;

/** A page opened from a profile link: load the public profile and open it (once per visit). */
export function startProfileVisit(pathname = location.pathname) {
  if (started) return;
  // Your profile link with its code (lib/profile-link.ts): the profile opens also when the owner
  // hides from People discovery, and Message starts a chat at once.
  const link = profileLink.link;
  if (link) {
    started = true;
    profileVisit.phase = "loading";
    void inspectProfileLink(link).then(
      (opened) => {
        setLinkOwner(opened.ownerId);
        profileVisit.phase = "ready";
        if (opened.own || !opened.profile) {
          clearProfileLink();
          profileVisit.problem = profileLinkProblem(new Error("own_profile_link"));
          void openPanel({ kind: "profile", id: "me" });
          return;
        }
        const person = directoryPerson(opened.profile, "public");
        void openPanel({ kind: "profile", id: person.id });
      },
      (error) => {
        clearProfileLink();
        profileVisit.problem = profileLinkProblem(error);
        profileVisit.phase = "missing";
      },
    );
    return;
  }
  const id = profileSharePath(pathname);
  if (!id) return;
  started = true;
  if (!id.startsWith(ACCOUNT_PREFIX)) {
    const known = demo.people.some((person) => person.id === id && !person.dummy);
    profileVisit.phase = known ? "ready" : "missing";
    if (known) void openPanel({ kind: "profile", id });
    return;
  }
  profileVisit.phase = "loading";
  void publicPersonFetch(id.slice(ACCOUNT_PREFIX.length)).then(
    (entry) => {
      const person = directoryPerson(entry, "public");
      profileVisit.phase = "ready";
      void openPanel({ kind: "profile", id: person.id });
    },
    () => { profileVisit.phase = "missing"; },
  );
}
