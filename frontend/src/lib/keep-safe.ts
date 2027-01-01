/**
 * When a guest is asked to keep the people they met (Guest and Plus): once the third person is there,
 * then quiet for 30 days after every "Not now". Decided on this device; the server learns nothing.
 * Native: SocialHubKit `KeepSafe.swift`.
 */
import { REAL_BACKEND } from "./backend/mode";
import type { Person } from "./types";

export const KEEP_SAFE_FROM = 3;
export const KEEP_SAFE_QUIET_DAYS = 30;
const KEY = "socialhub.keep-safe-asked";

/** The people someone really met, the latest first. `live`: the app also holds example people, who never count. */
export function metPeople<P extends Pick<Person, "id" | "connected" | "dummy" | "connectedAt">>(people: P[], live = REAL_BACKEND): P[] {
  return people.filter((person) => person.connected && !person.dummy && (!live || person.id.startsWith("acct:")))
    .sort((a, b) => (b.connectedAt ?? "").localeCompare(a.connectedAt ?? ""));
}

/** `askedAt`: the last time it was shown, 0 for never. A clock set back doesn't bring it back early. */
export function keepSafeDue(met: number, askedAt: number, now = Date.now()): boolean {
  return met >= KEEP_SAFE_FROM && (!askedAt || Math.abs(now - askedAt) >= KEEP_SAFE_QUIET_DAYS * 86_400_000);
}

export function keepSafeAskedAt(): number {
  try { return Number(localStorage.getItem(KEY)) || 0; } catch { return 0; }
}
export function keepSafeAsked(now = Date.now()) {
  try { localStorage.setItem(KEY, String(now)); } catch { /* storage off: it asks again next time */ }
}
