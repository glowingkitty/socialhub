/**
 * Share links for single posts (docs/specs/posting.md "Share links").
 *
 * A met or close-friends post is shared as `/s/<token>#k=<content key>`. The key lives only in
 * the URL fragment, which browsers never send to a server (not in requests, not in Referer).
 * `captureShareLink` runs first thing on page load: it keeps the token and key in memory only and
 * replaces the address with the Posts feed (`/#posts`), so neither is left in the address bar, the
 * history entry, a bookmark or a screenshot. The post opens at the top of the feed for this visit
 * (lib/shared-visit.ts, owner request 29 Nov 2026). Nothing here logs the URL.
 */
const SHARE_PATH = /^\/s\/([A-Za-z0-9_-]{16,64})\/?$/;

export interface ShareLink {
  token: string;
  /** The post's content key, or null when the link arrived without one (e.g. cut off). */
  key: string | null;
}

let captured: ShareLink | null = null;

/** Read and strip the key of a share link from the current address (call once at startup). */
export function captureShareLink(location: Location = window.location, history: History = window.history): ShareLink | null {
  const match = SHARE_PATH.exec(location.pathname);
  if (!match) return null;
  const params = new URLSearchParams(location.hash.slice(1));
  const key = params.get("k");
  captured = { token: match[1], key: key && key.length <= 200 ? key : captured?.token === match[1] ? captured.key : null };
  try {
    history.replaceState(history.state, "", "/#posts");
  } catch {
    /* The post still opens; the address keeps the link. */
  }
  // Pages opened from a share link never send a Referer with their path either.
  const meta = document.createElement("meta");
  meta.name = "referrer";
  meta.content = "no-referrer";
  document.head.append(meta);
  return captured;
}

/** The share link this page was opened with (after `captureShareLink`). */
export function sharedLink(): ShareLink | null {
  return captured;
}

export function isSharePath(pathname: string): boolean {
  return SHARE_PATH.test(pathname);
}

/** The full link to show, copy or encode as a QR code. */
export function shareUrl(urlPath: string, key?: string | null, origin = location.origin): string {
  const url = new URL(urlPath, origin).href;
  return key ? `${url}#k=${encodeURIComponent(key)}` : url;
}

const WARNED = "socialhub-share-link-warned";
/** Whether the author has seen the one-time warning about share links (this browser). */
export function shareLinkWarned(): boolean {
  try {
    return localStorage.getItem(WARNED) === "1";
  } catch {
    return false;
  }
}
export function rememberShareLinkWarning() {
  try {
    localStorage.setItem(WARNED, "1");
  } catch {
    /* Shown again next time. */
  }
}
