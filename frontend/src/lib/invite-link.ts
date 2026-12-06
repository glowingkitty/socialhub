/**
 * Contact invites (docs/specs/invite-links.md): `/i/<token>#f=<fingerprint>&n=<name>&a=1`, a
 * single-use sign-up link for one saved contact. (`/i/` links without `a=1` are profile links
 * shared before 6 Dec 2026: lib/profile-link.ts opens them as the owner's profile.)
 *
 * The token names the invite (the server knows only its hash). The fragment, which browsers never
 * send to a server, carries the owner's identity fingerprint and private name.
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
  /** The owner's private name from the link (may be empty). */
  name: string;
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
  const name = (params.get("n") ?? "").replace(/[\u0000-\u001f\u007f]/g, "").trim().slice(0, 60);
  return { token: match[1], fingerprint, name, forContact: true };
}

export function inviteUrl(link: InviteLink, origin = location.origin): string {
  const fragment = new URLSearchParams({ f: link.fingerprint });
  if (link.forContact) fragment.set("a", "1");
  if (link.name.trim()) fragment.set("n", link.name.trim());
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
    if (saved?.forContact && /^[A-Za-z0-9_-]{43}$/.test(saved.token) && FINGERPRINT.test(saved.fingerprint)) invite.link = { ...saved, name: String(saved.name ?? "") };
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
