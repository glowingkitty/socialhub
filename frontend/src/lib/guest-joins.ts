/**
 * Events joined without an account (docs/specs/home.md): the public list says nothing about the
 * reader, so this browser remembers them, sealed. A public calendar's entry stays here alone; for a
 * member's event the server has the answer and the host's list, everyone else sees only the count.
 */
import { applyJoined } from "./join-state";
import { privatePrefs } from "./secure-store";

const KEY = "socialhub-guest-joins-v1";
interface Joins { listings: string[]; events: string[] }
const ids = (value: unknown) => (Array.isArray(value) ? value.filter((id): id is string => typeof id === "string") : []);

export function guestJoins(): Joins {
  try {
    const kept = JSON.parse(privatePrefs.get(KEY) ?? "{}") as Partial<Joins>;
    return { listings: ids(kept.listings), events: ids(kept.events) };
  } catch {
    return { listings: [], events: [] };
  }
}
export function rememberGuestJoin(kind: keyof Joins, id: string, joined: boolean) {
  const all = guestJoins();
  all[kind] = [...all[kind].filter((known) => known !== id), ...(joined ? [id] : [])];
  if (all.listings.length || all.events.length) privatePrefs.set(KEY, JSON.stringify(all));
  else privatePrefs.remove(KEY);
  if (kind === "listings") applyJoined(all.listings, []);
}
export const forgetGuestJoins = () => privatePrefs.remove(KEY);
