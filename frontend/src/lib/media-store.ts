/**
 * The browser's encrypted media store (docs/specs/media-sync.md "6. Web").
 *
 * Chat photos (thumb, feed and full size) are kept in IndexedDB so they show at once on the next
 * visit and survive the server copy (30 days at most). Each part is sealed with AES-GCM under a
 * non-extractable WebCrypto key that is generated once per browser and stored in the same
 * database (a CryptoKey object can be stored, but script can't read the key out of it).
 *
 * Only photos are kept: videos, voice messages and files stream on tap and stay in the
 * in-memory cache of `chat-media.ts` for the session. Chat text is not kept here: on accounts it
 * already lives in the core's journal, which the core encrypts under the account master key
 * (`backend/core.worker.ts`, IndexedDB `socialhub-device-v1`).
 *
 * Every IndexedDB access is wrapped: without IndexedDB (private windows, blocked storage, an
 * evicted database) the app works as before, loading from the server each time.
 */

export type StoredPart = "thumb" | "feed" | "full";

/** What the store knows about one kept part, without decrypting it. */
export interface StoredMeta {
  key: string;
  chat: string;
  message: string;
  index: number;
  part: StoredPart;
  /** Bytes kept in this browser (the sealed part). */
  bytes: number;
  type: string;
  /** When the message was sent (ms), for the Storage screen. */
  at: number;
  filename?: string;
}
/** What IndexedDB holds: only the part key (ids), the chat id (index) and the size are readable;
 * the type, sent time and file name are sealed with the bytes (`metaIv`/`metaSealed`). Rows from
 * builds before 19 Dec 2026 carried them in clear and are resealed when first listed. */
interface Row {
  key: string;
  chat: string;
  bytes: number;
  iv: Uint8Array<ArrayBuffer>;
  sealed: ArrayBuffer;
  metaIv?: Uint8Array<ArrayBuffer>;
  metaSealed?: ArrayBuffer;
  /** Legacy clear fields. */
  message?: string; index?: number; part?: StoredPart; type?: string; at?: number; filename?: string;
}
type SealedMeta = Omit<StoredMeta, "key" | "chat" | "bytes">;
const metaAad = (key: string) => new TextEncoder().encode(`socialhub-media-meta:${key}`);
async function sealMeta(key: string, meta: SealedMeta) {
  const metaIv = crypto.getRandomValues(new Uint8Array(12));
  const metaSealed = await crypto.subtle.encrypt({ name: "AES-GCM", iv: metaIv, additionalData: metaAad(key) }, await mediaKey(), new TextEncoder().encode(JSON.stringify(meta)));
  return { metaIv, metaSealed };
}
async function openMeta(row: Row): Promise<StoredMeta> {
  if (!row.metaIv || !row.metaSealed) {
    const meta: SealedMeta = { message: row.message ?? "", index: row.index ?? 0, part: row.part ?? "full", type: row.type ?? "", at: row.at ?? 0, filename: row.filename };
    const resealed: Row = { key: row.key, chat: row.chat, bytes: row.bytes, iv: row.iv, sealed: row.sealed, ...(await sealMeta(row.key, meta)) };
    await run([PARTS], "readwrite", (t) => { t.objectStore(PARTS).put(resealed); }).catch(() => {});
    return { key: row.key, chat: row.chat, bytes: row.bytes, ...meta };
  }
  const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: row.metaIv, additionalData: metaAad(row.key) }, await mediaKey(), row.metaSealed);
  return { key: row.key, chat: row.chat, bytes: row.bytes, ...(JSON.parse(new TextDecoder().decode(plain)) as SealedMeta) };
}
/** One photo (all its kept sizes) on the Storage screen. */
export interface StoredItem {
  chat: string;
  message: string;
  index: number;
  bytes: number;
  at: number;
  filename?: string;
}
export interface ChatUsage {
  chat: string;
  bytes: number;
  files: number;
}
export interface MediaUsage {
  total: number;
  chats: ChatUsage[];
  /** Largest first. */
  items: StoredItem[];
}

const DB = "socialhub-media-v1";
const PARTS = "parts";
const KEYS = "keys";
const VOICE_MAPS = "voice-maps";
export const partKey = (chat: string, message: string, index: number, part: string) => `${chat}/${message}/${index}/${part}`;
const itemPrefix = (chat: string, message: string, index: number) => `${chat}/${message}/${index}/`;

let opened: Promise<IDBDatabase> | null = null;
function db(): Promise<IDBDatabase> {
  opened ??= new Promise<IDBDatabase>((resolve, reject) => {
    try {
      const request = indexedDB.open(DB, 2);
      request.onupgradeneeded = ({ oldVersion }) => {
        if (oldVersion < 1) {
          const store = request.result.createObjectStore(PARTS, { keyPath: "key" });
          store.createIndex("chat", "chat");
          request.result.createObjectStore(KEYS);
        }
        request.result.createObjectStore(VOICE_MAPS);
      };
      request.onsuccess = () => {
        // Deleting the database (sign out, Delete account) must not wait for this tab.
        request.result.onversionchange = () => { request.result.close(); opened = null; sealing = null; };
        resolve(request.result);
      };
      request.onerror = () => reject(request.error ?? new Error("media_store_unavailable"));
      request.onblocked = () => reject(new Error("media_store_blocked"));
    } catch (error) {
      reject(error);
    }
  }).catch((error) => {
    opened = null;
    throw error;
  });
  return opened;
}

function run<T>(stores: string[], mode: IDBTransactionMode, body: (t: IDBTransaction) => IDBRequest<T> | void): Promise<T> {
  return db().then((d) => new Promise<T>((resolve, reject) => {
    const t = d.transaction(stores, mode);
    const request = body(t);
    t.oncomplete = () => resolve(request ? request.result : (undefined as T));
    t.onabort = t.onerror = () => reject(t.error ?? new Error("media_store_failed"));
  }));
}

let sealing: Promise<CryptoKey> | null = null;
const mediaKey = () => key();
/** This browser's sealing key: made once, non-extractable, kept in IndexedDB. */
function key(): Promise<CryptoKey> {
  sealing ??= (async () => {
    const existing = await run<CryptoKey | undefined>([KEYS], "readonly", (t) => t.objectStore(KEYS).get("media"));
    if (existing) return existing;
    const made = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
    // Two tabs may race here: `add` keeps the first key, and both read it back.
    await run([KEYS], "readwrite", (t) => { t.objectStore(KEYS).add(made, "media"); }).catch(() => {});
    return (await run<CryptoKey | undefined>([KEYS], "readonly", (t) => t.objectStore(KEYS).get("media"))) ?? made;
  })().catch((error) => {
    sealing = null;
    throw error;
  });
  return sealing;
}

/** Whether this browser can keep media at all (IndexedDB and WebCrypto). */
export const mediaStoreAvailable = () =>
  typeof indexedDB !== "undefined" && typeof crypto !== "undefined" && !!crypto.subtle;

/** Keep one decrypted photo size, sealed. Failures are ignored (the server still has it). */
export async function putMedia(meta: Omit<StoredMeta, "key" | "bytes" | "type">, blob: Blob): Promise<boolean> {
  if (!mediaStoreAvailable()) return false;
  try {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const sealed = await crypto.subtle.encrypt({ name: "AES-GCM", iv }, await key(), await blob.arrayBuffer());
    const id = partKey(meta.chat, meta.message, meta.index, meta.part);
    const { chat, ...rest } = meta;
    const row: Row = { key: id, chat, bytes: sealed.byteLength, iv, sealed, ...(await sealMeta(id, { ...rest, type: blob.type })) };
    await run([PARTS], "readwrite", (t) => { t.objectStore(PARTS).put(row); });
    changedStore();
    return true;
  } catch {
    return false;
  }
}

/** One kept size, decrypted; undefined when this browser doesn't have it. */
export async function getMedia(chat: string, message: string, index: number, part: StoredPart): Promise<Blob | undefined> {
  if (!mediaStoreAvailable()) return undefined;
  try {
    const row = await run<Row | undefined>([PARTS], "readonly", (t) => t.objectStore(PARTS).get(partKey(chat, message, index, part)));
    if (!row) return undefined;
    const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: row.iv }, await key(), row.sealed);
    return new Blob([plain], { type: (await openMeta(row)).type });
  } catch {
    return undefined;
  }
}

// Small derived notes follow the media vault lifecycle, without counting as downloaded audio.
type VoiceMapRow = Pick<Row, "iv" | "sealed">;
/** Small derived text (an on-device summary), sealed and deleted with the chat's media. `context` binds it to its source. */
export async function getSealedNote(id: string, context: string): Promise<string | undefined> {
  if (!mediaStoreAvailable()) return;
  try {
    const row = await run<VoiceMapRow | undefined>([VOICE_MAPS], "readonly", (t) => t.objectStore(VOICE_MAPS).get(id));
    if (!row) return;
    const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: row.iv, additionalData: new TextEncoder().encode(`${id}:${context}`) },
      await key(), row.sealed);
    return new TextDecoder().decode(plain);
  } catch {
    return undefined;
  }
}

export async function putSealedNote(id: string, context: string, text: string) {
  if (!mediaStoreAvailable()) return;
  try {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const sealed = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: new TextEncoder().encode(`${id}:${context}`) },
      await key(), new TextEncoder().encode(text));
    await run([VOICE_MAPS], "readwrite", (t) => { t.objectStore(VOICE_MAPS).put({ iv, sealed }, id); });
  } catch {
    // Without storage the summary still shows until the page reloads.
  }
}

export async function deleteSealedNotes(chat: string, message?: string) {
  if (!mediaStoreAvailable()) return;
  const prefix = message ? `${chat}/${message}/` : `${chat}/`;
  await run([VOICE_MAPS], "readwrite", (t) => {
    const request = t.objectStore(VOICE_MAPS).openKeyCursor(IDBKeyRange.bound(prefix, `${prefix}\uffff`));
    request.onsuccess = () => {
      const cursor = request.result;
      if (!cursor) return;
      t.objectStore(VOICE_MAPS).delete(cursor.key);
      cursor.continue();
    };
  }).catch(() => {});
}

async function metas(chat?: string): Promise<StoredMeta[]> {
  if (!mediaStoreAvailable()) return [];
  try {
    const rows = await run<Row[]>([PARTS], "readonly", (t) => chat
      ? t.objectStore(PARTS).index("chat").getAll(chat)
      : t.objectStore(PARTS).getAll());
    const out: StoredMeta[] = [];
    for (const row of rows) out.push(await openMeta(row).catch(() => ({ key: row.key, chat: row.chat, bytes: row.bytes, message: "", index: 0, part: "full" as const, type: "", at: 0 })));
    return out;
  } catch {
    return [];
  }
}

/** Space used in this browser: per chat (largest first, with file counts) and per photo. */
export async function mediaUsage(): Promise<MediaUsage> {
  const items = new Map<string, StoredItem>();
  for (const meta of await metas()) {
    const id = itemPrefix(meta.chat, meta.message, meta.index);
    const item = items.get(id) ?? { chat: meta.chat, message: meta.message, index: meta.index, bytes: 0, at: meta.at, filename: meta.filename };
    item.bytes += meta.bytes;
    items.set(id, item);
  }
  const chats = new Map<string, ChatUsage>();
  for (const item of items.values()) {
    const usage = chats.get(item.chat) ?? { chat: item.chat, bytes: 0, files: 0 };
    usage.bytes += item.bytes;
    usage.files += 1;
    chats.set(item.chat, usage);
  }
  const list = [...items.values()].sort((a, b) => b.bytes - a.bytes);
  return {
    total: list.reduce((sum, item) => sum + item.bytes, 0),
    chats: [...chats.values()].sort((a, b) => b.bytes - a.bytes),
    items: list,
  };
}

async function remove(keys: string[]) {
  if (!keys.length) return;
  try {
    await run([PARTS], "readwrite", (t) => { for (const k of keys) t.objectStore(PARTS).delete(k); });
  } finally {
    changedStore();
  }
}

/** Delete one photo (all its sizes) from this browser only. */
export async function deleteStoredItem(chat: string, message: string, index: number) {
  const prefix = itemPrefix(chat, message, index);
  await remove((await metas(chat)).filter(({ key }) => key.startsWith(prefix)).map(({ key }) => key));
}

/** Delete every kept photo of one chat from this browser only. */
export async function deleteStoredChat(chat: string) {
  await deleteSealedNotes(chat);
  await remove((await metas(chat)).map(({ key }) => key));
}

/** Sign out: forget every kept photo and the key. */
export async function clearMediaStore() {
  if (!mediaStoreAvailable()) return;
  try {
    await run([PARTS, KEYS, VOICE_MAPS], "readwrite", (t) => {
      t.objectStore(PARTS).clear();
      t.objectStore(KEYS).clear();
      t.objectStore(VOICE_MAPS).clear();
    });
  } catch {
    // Nothing kept.
  }
  sealing = null;
  changedStore();
}

/** Listeners for the Storage screen (a part was kept or deleted). */
const listeners = new Set<() => void>();
function changedStore() {
  for (const listener of listeners) listener();
}
export function onMediaStoreChange(listener: () => void) {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}
