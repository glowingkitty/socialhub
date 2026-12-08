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

export const CHAT_LIST_DB = "socialhub-chat-list-v1";
const VERSION = 1;
const RECORD = "current";

/** One cached chat partner (only what a chat row draws). */
export type CachedPerson = Pick<Person, "id" | "name" | "handle"> & { picture?: Uint8Array; pictureAi?: boolean };
/** One cached chat: the conversation with only its last message, and the group photo as bytes. */
export type CachedChat = Omit<Conversation, "messages" | "group"> & {
  messages: Message[];
  group?: Omit<NonNullable<Conversation["group"]>, "photo"> & { photo?: Uint8Array; photoVersion?: number };
};
export type ChatListSnapshot = { v: number; account: string; savedAt: string; chats: CachedChat[]; people: CachedPerson[] };

/** One AES-GCM sealed record in its own IndexedDB database under a non-extractable key (the
 * chat list here; the offline feed in feed-cache.ts). */
export function sealedRecord<T extends { v: number; account: string; savedAt: string }>(dbName: string, label: string, version: number) {
  const aad = new TextEncoder().encode(`${label}:${version}`);
  function open(): Promise<IDBDatabase> {
    return new Promise((resolve, reject) => {
      const request = indexedDB.open(dbName, 1);
      request.onupgradeneeded = () => {
        request.result.createObjectStore("keys");
        request.result.createObjectStore("lists");
      };
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error ?? new Error("sealed_record_unavailable"));
      request.onblocked = () => reject(new Error("sealed_record_blocked"));
    });
  }
  async function key(db: IDBDatabase, create: boolean): Promise<CryptoKey | null> {
    const existing = await run<CryptoKey>(db, "keys", "readonly", (s) => s.get("list"));
    if (existing || !create) return existing ?? null;
    const fresh = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
    await run(db, "keys", "readwrite", (s) => void s.put(fresh, "list"));
    return fresh;
  }
  return {
    /** The sealed record, or null (none yet, storage blocked, or it doesn't open: then it is dropped). */
    async load(): Promise<T | null> {
      if (typeof indexedDB === "undefined" || !globalThis.crypto?.subtle) return null;
      let db: IDBDatabase | undefined;
      try {
        db = await open();
        const sealed = await run<{ iv: Uint8Array<ArrayBuffer>; data: ArrayBuffer }>(db, "lists", "readonly", (s) => s.get(RECORD));
        if (!sealed) return null;
        const k = await key(db, false);
        if (!k) throw new Error("sealed_record_key_missing");
        const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: sealed.iv, additionalData: aad }, k, sealed.data);
        const record = decode<T>(new TextDecoder().decode(plain));
        if (record.v !== version || !record.account) throw new Error("sealed_record_version");
        return record;
      } catch {
        // Tampered, from an older version or a lost key: never shown, and gone.
        if (db) await run(db, "lists", "readwrite", (s) => void s.delete(RECORD)).catch(() => {});
        return null;
      } finally {
        db?.close();
      }
    },
    /** Seal and store the record (replaces the previous one). */
    async save(record: Omit<T, "v" | "savedAt">): Promise<void> {
      if (typeof indexedDB === "undefined" || !globalThis.crypto?.subtle) return;
      const db = await open();
      try {
        const k = (await key(db, true))!;
        const iv = crypto.getRandomValues(new Uint8Array(12));
        const plain = new TextEncoder().encode(encode({ ...record, v: version, savedAt: new Date().toISOString() }));
        const data = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: aad }, k, plain);
        await run(db, "lists", "readwrite", (s) => void s.put({ iv, data }, RECORD));
      } finally {
        db.close();
      }
    },
    /** Forget the record and its key. */
    async clear(): Promise<void> {
      if (typeof indexedDB === "undefined") return;
      await new Promise<void>((resolve) => {
        const request = indexedDB.deleteDatabase(dbName);
        request.onsuccess = request.onerror = () => resolve();
        request.onblocked = () => setTimeout(resolve, 1500);
      });
    },
  };
}

function run<T>(db: IDBDatabase, store: string, mode: IDBTransactionMode, body: (s: IDBObjectStore) => IDBRequest<T> | void): Promise<T | undefined> {
  return new Promise((resolve, reject) => {
    const tx = db.transaction(store, mode);
    const request = body(tx.objectStore(store));
    tx.oncomplete = () => resolve(request ? request.result : undefined);
    tx.onabort = tx.onerror = () => reject(tx.error ?? new Error("sealed_record_failed"));
  });
}

/** Uint8Arrays survive JSON as base64 strings tagged `{ $b }`. */
function encode(value: unknown): string {
  return JSON.stringify(value, (_key, v: unknown) => {
    if (!(v instanceof Uint8Array)) return v;
    let s = "";
    for (const b of v) s += String.fromCharCode(b);
    return { $b: btoa(s) };
  });
}
function decode<T>(text: string): T {
  return JSON.parse(text, (_key, v: unknown) =>
    v && typeof v === "object" && typeof (v as { $b?: unknown }).$b === "string" && Object.keys(v).length === 1
      ? Uint8Array.from(atob((v as { $b: string }).$b), (c) => c.charCodeAt(0))
      : v) as T;
}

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
