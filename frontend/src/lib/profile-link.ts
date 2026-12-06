/**
 * Profile links (docs/specs/profile-links.md, owner decision 6 Dec 2026).
 *
 * `/u/<account id>#c=<code>&f=<fingerprint>`: your public profile with one stable secret code.
 * Anyone holding it, guests and people without any account included, sees your public profile
 * straight away (no sign-up wall) and can message you at once: the chat arrives in your Chats as
 * a normal chat "via your link". The fragment, which browsers never send to a server, carries the
 * code and your identity fingerprint (the opener's device checks the server's answer against it).
 * Links shared before (`/i/<code>#f=…&n=…`) lead to the same profile.
 *
 * Without the code (`/u/<id>` from someone sharing your profile, People, search, a post) only
 * signed-up accounts can send you a message request.
 *
 * `captureProfileLink` runs first thing on page load: it keeps the code in memory (and this tab's
 * sessionStorage, so signing up in between keeps it) and leaves only `/u/<id>` in the address bar.
 */
import { API_URL } from "./backend/mode";
import type { DirectoryEntry } from "./public-directory";
import { observable } from "./store";

const CODE = /^[A-Za-z0-9_-]{43}$/;
const FINGERPRINT = /^[0-9a-f]{64}$/;
const OWNER = /^[A-Za-z0-9_-]{1,64}$/;
const PROFILE_PATH = /^\/u\/([A-Za-z0-9_-]{1,64})\/?$/;
const OLD_INVITE_PATH = /^\/i\/([A-Za-z0-9_-]{43})\/?$/;
const STORAGE = "socialhub-profile-link";

export interface ProfileLink {
  /** The owner's account id (from `/u/<id>`); old `/i/` links have none until opened. */
  ownerId?: string;
  code: string;
  /** The owner's identity fingerprint; may be empty (then the server's answer is trusted). */
  fingerprint: string;
}

/** The link this tab was opened with. */
export const profileLink = observable({ link: null as ProfileLink | null });
/** The name sheet for Message without an identity on this device: the person (`acct:<id>`). */
export const profileLinkSheet = observable({ personId: "" });

export function parseProfileLink(pathname: string, hash: string): ProfileLink | null {
  const params = new URLSearchParams(hash.replace(/^#/, ""));
  const fingerprint = FINGERPRINT.test(params.get("f") ?? "") ? params.get("f")! : "";
  const profile = PROFILE_PATH.exec(pathname);
  if (profile) {
    const code = params.get("c") ?? "";
    return CODE.test(code) ? { ownerId: profile[1], code, fingerprint } : null;
  }
  const old = OLD_INVITE_PATH.exec(pathname);
  // `a=1`: a single-use invite for a saved contact (lib/invite-link.ts), not a profile link.
  if (old && params.get("a") !== "1") return { code: old[1], fingerprint };
  return null;
}

export function profileLinkUrl(link: { id: string; code: string; fingerprint: string }, origin = location.origin): string {
  const fragment = new URLSearchParams({ c: link.code });
  if (link.fingerprint) fragment.set("f", link.fingerprint);
  return `${origin}/u/${encodeURIComponent(link.id)}#${fragment.toString()}`;
}

/** Read the code from the current address and leave only the profile path (call once at startup). */
export function captureProfileLink(location: Location = window.location, history: History = window.history): ProfileLink | null {
  const link = parseProfileLink(location.pathname, location.hash);
  if (link) {
    try {
      history.replaceState(history.state, "", link.ownerId ? `/u/${link.ownerId}` : "/#people");
    } catch {
    }
    const meta = document.createElement("meta");
    meta.name = "referrer";
    meta.content = "no-referrer";
    document.head.append(meta);
    try {
      sessionStorage.setItem(STORAGE, JSON.stringify(link));
    } catch {
    }
    profileLink.link = link;
    return link;
  }
  try {
    const saved = JSON.parse(sessionStorage.getItem(STORAGE) ?? "null") as ProfileLink | null;
    if (saved && CODE.test(saved.code) && (!saved.ownerId || OWNER.test(saved.ownerId))) {
      profileLink.link = { code: saved.code, ownerId: saved.ownerId, fingerprint: FINGERPRINT.test(saved.fingerprint ?? "") ? saved.fingerprint : "" };
    }
  } catch {
  }
  return profileLink.link;
}

/** The link's code if it belongs to this person (`acct:<id>`), else null. */
export function linkFor(personId: string): ProfileLink | null {
  const link = profileLink.link;
  return link?.ownerId && `acct:${link.ownerId}` === personId ? link : null;
}

/** An old `/i/` link names its owner once opened. */
export function setLinkOwner(ownerId: string) {
  const link = profileLink.link;
  if (!link || !OWNER.test(ownerId)) return;
  profileLink.link = { ...link, ownerId };
  try {
    sessionStorage.setItem(STORAGE, JSON.stringify(profileLink.link));
  } catch {
  }
}

/** Forget the link (it doesn't work, or its chat is open and kept by the chat list now). */
export function clearProfileLink() {
  profileLink.link = null;
  try {
    sessionStorage.removeItem(STORAGE);
  } catch {
  }
}

export interface OpenedLink {
  ownerId: string;
  own: boolean;
  profile: DirectoryEntry | null;
}
/** Open the link on the server (no session needed): the owner and their public profile. */
export async function inspectProfileLink(link: ProfileLink): Promise<OpenedLink> {
  const body: Record<string, string> = { token: link.code };
  if (link.ownerId) body.owner_id = link.ownerId;
  const response = await fetch(`${API_URL}/profile-links/inspect`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify(body),
    referrerPolicy: "no-referrer",
  });
  const answer = await response.json().catch(() => ({})) as { detail?: string; owner_id?: string; own?: boolean; profile?: DirectoryEntry | null };
  if (!response.ok) throw new Error(answer.detail || `profile_link_${response.status}`);
  return { ownerId: String(answer.owner_id ?? ""), own: answer.own === true, profile: answer.profile ?? null };
}

/** What a link that can't be used means for the visitor. */
export function profileLinkProblem(error: unknown): string {
  const code = error instanceof Error ? error.message : String(error ?? "");
  if (/profile_link_unavailable|_404/.test(code)) return "This link doesn’t work anymore. Ask them for their current profile link.";
  if (/own_profile_link/.test(code)) return "This is your own profile link. Share it with people you want to hear from.";
  if (/verification_failed|identity_changed/.test(code)) return "This link doesn’t match the person it names. Ask them to send it again.";
  if (/profile_link_busy/.test(code)) return "They’re getting a lot of new messages right now. Try again later.";
  if (/rate_limited|_429/.test(code)) return "Too many new chats right now. Try again later.";
  return "Couldn’t open this profile link. Try again.";
}
