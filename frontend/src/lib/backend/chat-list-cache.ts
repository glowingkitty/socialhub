/**
 * The chat list as this browser last showed it, so Chats opens instantly (docs/specs/chat-list.md).
 *
 * - What: per chat its id, title, members, group name and thumbnail, the last message (for the
 *   preview line), unread count, pin/archive/mute flags and sort order; per chat partner the
 *   shown name and a small picture. Nothing that isn't already decrypted on this device, and
 *   nothing is sent anywhere.
 * - How it is kept: one AES-GCM sealed record in IndexedDB `socialhub-chat-list-v1`, under a
 *   256-bit key that is generated here as a non-extractable WebCrypto `CryptoKey` and stored
 *   only as that object (structured clone), never exported. The account id is inside the sealed
 *   record (nothing readable is stored); when the core opens another account (or
 *   none), the list is dropped at once. Same at-rest protection as the device journal's wrapped
 *   master key (core.worker.ts).
 * - Cleared on sign-out, account deletion and "Remove this device's data" (wipeDevice deletes
 *   every `socialhub*` database) and whenever the core opens a different account or none.
 *
 * Page-side on purpose: the list draws before the WASM core has even loaded. Only the browser's
 * own WebCrypto is used (no cryptography of our own).
 */
import type { Conversation, Message, Person } from "../types";
import { sealedRecord } from "../secure-store";

export const CHAT_LIST_DB = "socialhub-chat-list-v1";
const VERSION = 2;
const RECORD = "current";

/** One cached chat partner (only what a chat row draws). */
export type CachedPerson = Pick<Person, "id" | "name" | "handle"> & { picture?: Uint8Array; pictureAi?: boolean; /** Their public photo: any other waits for the connections (real.ts `heldAvatars`). */ picturePublic?: boolean };
/** One cached chat: the conversation with only its last message, and the group photo as bytes. */
export type CachedChat = Omit<Conversation, "messages" | "group"> & {
  messages: Message[];
  group?: Omit<NonNullable<Conversation["group"]>, "photo"> & { photo?: Uint8Array; photoVersion?: number };
};
export type ChatListSnapshot = { v: number; account: string; savedAt: string; chats: CachedChat[]; people: CachedPerson[] };

/** The sealed record now lives in the shared secure store (lib/secure-store.ts); re-exported
 * for its earlier callers (feed-cache.ts, real.ts). */
export { sealedRecord };

const chatList = sealedRecord<ChatListSnapshot>(CHAT_LIST_DB, "socialhub-chat-list", VERSION);

/** The sealed list, or null (none yet, storage blocked, or it doesn't open: then it is dropped). */
export function loadChatList(): Promise<ChatListSnapshot | null> {
  return chatList.load();
}

/** Seal and store the list (replaces the previous one). */
export function saveChatList(snapshot: Omit<ChatListSnapshot, "v" | "savedAt">): Promise<void> {
  return chatList.save(snapshot);
}

/** Forget the list and its key (another account opened here, or none). */
export function clearChatList(): Promise<void> {
  return chatList.clear();
}
