/**
 * New contact invites use `/i#t=<token>&f=<fingerprint>&a=1` so web servers
 * never receive the token on the landing request. Old contact invites still open.
 * Only the token and the inviter's fingerprint are carried in the link.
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
  if (!match && pathname !== "/i" && pathname !== "/i/") return null;
  const params = new URLSearchParams(hash.replace(/^#/, ""));
  const fingerprint = params.get("f") ?? "";
  if (!FINGERPRINT.test(fingerprint)) return null;
  if (params.get("a") !== "1") return null;
  const token = match?.[1] ?? params.get("t") ?? "";
  if (!/^[A-Za-z0-9_-]{43}$/.test(token)) return null;
  return { token, fingerprint, forContact: true };
}

export function inviteUrl(link: InviteLink, origin = location.origin): string {
  const fragment = new URLSearchParams({ f: link.fingerprint });
  if (link.forContact) {
    fragment.set("a", "1");
    fragment.set("t", link.token);
    return `${origin}/i#${fragment.toString()}`;
  }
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
