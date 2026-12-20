/**
 * Blocked people (after a report, a message request, or Block in a chat's info page): their posts
 * and comments are no longer shown to you. They are not told. Remembered on this device and, for
 * accounts, in the private settings record (end-to-end encrypted, synced to the account's other
 * devices), like the AI media filter.
 *
 * Block from a chat (owner, 5 Dec 2026, `blockFromChat`) goes further: it ends the connection,
 * removes them from your people, stops their messages and calls and any new message request
 * (the server's block, docs/specs/message-requests.md "Block"). Settings → Privacy and security →
 * Blocked people lists everyone and undoes it (`unblockPerson`); unblocking never reconnects.
 * Apple: `AppModel+Blocks.swift`.
 */
import { privatePrefs } from "./secure-store";
import { backend } from "./backend";
import { observable } from "./store";

const KEY = "socialhub-blocked-people";

function stored(): string[] {
  try {
    const list = JSON.parse(privatePrefs.get(KEY) ?? "[]");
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
  try { privatePrefs.set(KEY, JSON.stringify(blocks.ids)); } catch { /* this visit only */ }
  void backend().preferences?.set("blocked_people", blocks.ids).catch(() => {});
}

/** After signing in: the account's synced list joins this device's. */
export async function syncBlocks() {
  const prefs = await backend().preferences?.get().catch(() => null);
  const list = prefs?.blocked_people;
  if (!Array.isArray(list)) return;
  blocks.ids = [...new Set([...blocks.ids, ...list.filter((id): id is string => typeof id === "string")])];
  try { privatePrefs.set(KEY, JSON.stringify(blocks.ids)); } catch { /* this visit only */ }
}

function save() {
  try { privatePrefs.set(KEY, JSON.stringify(blocks.ids)); } catch { /* this visit only */ }
  void backend().preferences?.set("blocked_people", blocks.ids).catch(() => {});
}

/**
 * Block from a chat's info page: the server block (which also ends the connection for accounts)
 * and the synced list. Demo people lose the connection on this device.
 */
export async function blockFromChat(person: { id: string; connected?: boolean; closeFriend?: boolean }) {
  const remote = backend().block;
  if (remote && person.id.startsWith("acct:")) {
    await remote(person.id);
    await backend().refreshPeople?.().catch(() => {});
  } else {
    person.connected = false;
    person.closeFriend = false;
  }
  blockPerson(person.id);
}

/** Settings → Blocked people: undo a block. It never reconnects (a new "We've met" is needed). */
export async function unblockPerson(personId: string) {
  const remote = backend().unblock;
  if (remote && personId.startsWith("acct:")) await remote(personId);
  blocks.ids = blocks.ids.filter((id) => id !== personId);
  save();
}
