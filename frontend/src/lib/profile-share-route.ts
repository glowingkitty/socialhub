/** `/u/<account id>` (demo people: `/u/~<id>`), the shared public-profile link (lib/profile-share.ts). */
const ACCOUNT_PREFIX = "acct:";
const PATH = /^\/u\/([^/]+)\/?$/;

/** The person id a `/u/…` path names, or null. */
export function profileSharePath(pathname: string): string | null {
  const match = PATH.exec(pathname);
  if (!match) return null;
  let raw: string;
  try { raw = decodeURIComponent(match[1]); } catch { return null; }
  if (!raw || raw.length > 128) return null;
  return raw.startsWith("~") ? raw.slice(1) : `${ACCOUNT_PREFIX}${raw}`;
}
