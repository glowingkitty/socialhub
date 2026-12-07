/**
 * Contact invites (docs/specs/invite-links.md): `/i/<token>#f=<fingerprint>&a=1`, a
 * single-use sign-up link for one saved contact. (`/i/` links without `a=1` are profile links
 * shared before 6 Dec 2026: lib/profile-link.ts opens them as the owner's profile.)
 *
 * The token names the invite (the server knows only its hash). The fragment, which browsers never
 * send to a server, carries the owner's identity fingerprint, and no name (owner, 6 Dec 2026): a
 * forwarded link shows nobody's name, and the invitee sees it only after connecting. A name in
 * older links (`n=`) is ignored.
 *
 * `captureInviteLink` runs first thing on page load: it keeps the link in memory (and in this
 * tab's sessionStorage, so signing up in between keeps it) and replaces the address with People,
 * so the token never stays in the address bar, history, a bookmark or a screenshot.
 */
import { observable } from "./store";

const INVITE_PATH = /^\/i\/([A-Za-z0-9_-]{43})\/?$/;
const FINGERPRINT = /^[0-9a-f]{64}$/;
const STORAGE = "socialhub-invite";

export interface InviteLink {
  token: string;
  fingerprint: string;
  forContact?: boolean;
}

export const invite = observable({ link: null as InviteLink | null });

export function parseInviteLink(pathname: string, hash: string): InviteLink | null {
  const match = INVITE_PATH.exec(pathname);
  if (!match) return null;
  const params = new URLSearchParams(hash.replace(/^#/, ""));
  const fingerprint = params.get("f") ?? "";
  if (!FINGERPRINT.test(fingerprint)) return null;
  if (params.get("a") !== "1") return null;
  return { token: match[1], fingerprint, forContact: true };
}

export function inviteUrl(link: InviteLink, origin = location.origin): string {
  const fragment = new URLSearchParams({ f: link.fingerprint });
  if (link.forContact) fragment.set("a", "1");
  return `${origin}/i/${link.token}#${fragment.toString()}`;
}

/** Read and strip an invite link from the current address (call once at startup). */
export function captureInviteLink(location: Location = window.location, history: History = window.history): InviteLink | null {
  const link = parseInviteLink(location.pathname, location.hash);
  if (link) {
    try {
      history.replaceState(history.state, "", "/#people");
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
    invite.link = link;
    return link;
  }
  try {
    const saved = JSON.parse(sessionStorage.getItem(STORAGE) ?? "null") as InviteLink | null;
    if (saved?.forContact && /^[A-Za-z0-9_-]{43}$/.test(saved.token) && FINGERPRINT.test(saved.fingerprint)) invite.link = { token: saved.token, fingerprint: saved.fingerprint, forContact: true };
  } catch {
  }
  return invite.link;
}

/** Done with the invite (sent, dismissed or invalid). */
export function clearInvite() {
  invite.link = null;
  try {
    sessionStorage.removeItem(STORAGE);
  } catch {
  }
}
