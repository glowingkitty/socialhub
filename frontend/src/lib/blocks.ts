/**
 * Blocked people (offered after a report): their posts and comments are no longer shown to you.
 * They are not told. Remembered on this device and, for accounts, in the private settings record
 * (end-to-end encrypted, synced to the account's other devices), like the AI media filter.
 * The server has no block of its own yet: connections and follows are left as they are.
 */
import { backend } from "./backend";
import { observable } from "./store";

const KEY = "socialhub-blocked-people";

function stored(): string[] {
  try {
    const list = JSON.parse(localStorage.getItem(KEY) ?? "[]");
    return Array.isArray(list) ? list.filter((id): id is string => typeof id === "string") : [];
  } catch {
    return [];
  }
}

export const blocks = observable({ ids: typeof window === "undefined" ? [] as string[] : stored() });

export const isBlocked = (personId: string | undefined) => !!personId && blocks.ids.includes(personId);

export function blockPerson(personId: string) {
  if (isBlocked(personId)) return;
  blocks.ids = [...blocks.ids, personId];
  try { localStorage.setItem(KEY, JSON.stringify(blocks.ids)); } catch { /* this visit only */ }
  void backend().preferences?.set("blocked_people", blocks.ids).catch(() => {});
}

/** After signing in: the account's synced list joins this device's. */
export async function syncBlocks() {
  const prefs = await backend().preferences?.get().catch(() => null);
  const list = prefs?.blocked_people;
  if (!Array.isArray(list)) return;
  blocks.ids = [...new Set([...blocks.ids, ...list.filter((id): id is string => typeof id === "string")])];
  try { localStorage.setItem(KEY, JSON.stringify(blocks.ids)); } catch { /* this visit only */ }
}
