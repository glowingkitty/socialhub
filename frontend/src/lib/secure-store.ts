/**
 * The one way this browser keeps private data at rest (AGENTS.md "Private data at rest";
 * docs/legal/data-inventory.md section 1).
 *
 * Everything private that the page keeps outside the core's sealed device journal goes through
 * here: an AES-GCM sealed record or a set of sealed blobs, each in its own IndexedDB database,
 * under a 256-bit key generated in this browser as a non-extractable WebCrypto `CryptoKey`. The
 * key is stored only as that object (structured clone) and can never be exported, so a copy of
 * the profile folder holds ciphertext and an unusable key handle. Only already-public data
 * (public events, spaces, public profiles and posts) and preferences without personal data may
 * be kept in the clear (localStorage), and `scripts/check-private-storage.mjs` fails on new
 * direct storage writes outside this module and the listed exceptions.
 *
 * Containers: every store takes an optional `container` (one per signed-in account on this
 * browser, multi-account). "" (the default) keeps today's single-account database names, so
 * existing installs are container #1. Another container is a random local id (never the
 * account id); its databases are named `<name>@<container>` and `clearContainer` removes them.
 *
 * Only the browser's own WebCrypto is used (no cryptography of our own).
 */

export const SECURE_PREFIX = "socialhub-";

/** The IndexedDB name of a store in a container ("" = the legacy single-account name). */
export function secureDbName(name: string, container = ""): string {
  if (!name.startsWith(SECURE_PREFIX)) throw new Error("secure_store_name");
  if (container && !/^[A-Za-z0-9_-]{1,64}$/.test(container)) throw new Error("secure_store_container");
  return container ? `${name}@${container}` : name;
}

export const secureStoreAvailable = () => typeof indexedDB !== "undefined" && !!globalThis.crypto?.subtle;

/** Sealed writes in progress anywhere in this module (tests wait for them before a reload). */
const pendingWrites = new Set<Promise<unknown>>();
function track<T>(write: Promise<T>): Promise<T> {
  pendingWrites.add(write);
  void write.finally(() => pendingWrites.delete(write)).catch(() => {});
  return write;
}

type Sealed = { iv: Uint8Array<ArrayBuffer>; data: ArrayBuffer };

function openDb(dbName: string, stores: string[]): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(dbName, 1);
    request.onupgradeneeded = () => {
      for (const store of stores) if (!request.result.objectStoreNames.contains(store)) request.result.createObjectStore(store);
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error ?? new Error("secure_store_unavailable"));
    request.onblocked = () => reject(new Error("secure_store_blocked"));
  });
}

function run<T>(db: IDBDatabase, store: string, mode: IDBTransactionMode, body: (s: IDBObjectStore) => IDBRequest<T> | void): Promise<T | undefined> {
  return new Promise((resolve, reject) => {
    const tx = db.transaction(store, mode);
    const request = body(tx.objectStore(store));
    tx.oncomplete = () => resolve(request ? request.result : undefined);
    tx.onabort = tx.onerror = () => reject(tx.error ?? new Error("secure_store_failed"));
    // Commit at once instead of on the next task: a reload right after a change keeps it.
    if (mode === "readwrite") tx.commit?.();
  });
}

async function storeKey(db: IDBDatabase, slot: string, create: boolean): Promise<CryptoKey | null> {
  const existing = await run<CryptoKey>(db, "keys", "readonly", (s) => s.get(slot));
  if (existing || !create) return existing ?? null;
  const fresh = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
  // Two first writes at once (another tab, or two stores of one page) must agree on one key:
  // keep a key another write stored meanwhile, in the same transaction.
  return new Promise<CryptoKey>((resolve, reject) => {
    const tx = db.transaction("keys", "readwrite");
    const keys = tx.objectStore("keys");
    let key = fresh;
    const read = keys.get(slot);
    read.onsuccess = () => {
      if (read.result) key = read.result as CryptoKey;
      else keys.put(fresh, slot);
    };
    tx.oncomplete = () => resolve(key);
    tx.onabort = tx.onerror = () => reject(tx.error ?? new Error("secure_store_failed"));
  });
}

async function seal(key: CryptoKey, aad: Uint8Array<ArrayBuffer>, plain: BufferSource): Promise<Sealed> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: aad }, key, plain);
  return { iv, data };
}

function unseal(key: CryptoKey, aad: Uint8Array<ArrayBuffer>, sealed: Sealed): Promise<ArrayBuffer> {
  return crypto.subtle.decrypt({ name: "AES-GCM", iv: sealed.iv, additionalData: aad }, key, sealed.data);
}

/** Delete one IndexedDB database (resolves also when blocked by another tab, after a moment). */
export function deleteDatabase(dbName: string): Promise<void> {
  if (typeof indexedDB === "undefined") return Promise.resolve();
  return new Promise<void>((resolve) => {
    const request = indexedDB.deleteDatabase(dbName);
    request.onsuccess = request.onerror = () => resolve();
    request.onblocked = () => setTimeout(resolve, 1500);
  });
}

/** Uint8Arrays survive JSON as base64 strings tagged `{ $b }`. */
export function encodeJson(value: unknown): string {
  return JSON.stringify(value, (_key, v: unknown) => {
    if (!(v instanceof Uint8Array)) return v;
    let s = "";
    for (const b of v) s += String.fromCharCode(b);
    return { $b: btoa(s) };
  });
}
export function decodeJson<T>(text: string): T {
  return JSON.parse(text, (_key, v: unknown) =>
    v && typeof v === "object" && typeof (v as { $b?: unknown }).$b === "string" && Object.keys(v).length === 1
      ? Uint8Array.from(atob((v as { $b: string }).$b), (c) => c.charCodeAt(0))
      : v) as T;
}

const RECORD = "current";

/** One AES-GCM sealed JSON record in its own database (the chat list, the offline feed, the own
 * profile photo, the demo state). `account` is inside the sealed record, never readable. */
export function sealedRecord<T extends { v: number; account: string; savedAt: string }>(
  name: string, label: string, version: number, options: { container?: string } = {},
) {
  // Resolved on every open: stores made at module load follow the container chosen later.
  const dbName = () => secureDbName(name, options.container);
  const aad = new TextEncoder().encode(`${label}:${version}`);
  const open = () => openDb(dbName(), ["keys", "lists"]);
  return {
    get dbName() { return dbName(); },
    /** The record, or null (none yet, storage blocked, or it doesn't open: then it is dropped). */
    async load(): Promise<T | null> {
      if (!secureStoreAvailable()) return null;
      let db: IDBDatabase | undefined;
      try {
        db = await open();
        const sealed = await run<Sealed>(db, "lists", "readonly", (s) => s.get(RECORD));
        if (!sealed) return null;
        const k = await storeKey(db, "list", false);
        if (!k) throw new Error("secure_store_key_missing");
        const record = decodeJson<T>(new TextDecoder().decode(await unseal(k, aad, sealed)));
        if (record.v !== version || !record.account) throw new Error("secure_store_version");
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
    save: (record: Omit<T, "v" | "savedAt">): Promise<void> => track((async () => {
      if (!secureStoreAvailable()) return;
      const db = await open();
      try {
        const k = (await storeKey(db, "list", true))!;
        const plain = new TextEncoder().encode(encodeJson({ ...record, v: version, savedAt: new Date().toISOString() }));
        const sealed = await seal(k, aad, plain);
        await run(db, "lists", "readwrite", (s) => void s.put(sealed, RECORD));
      } finally {
        db.close();
      }
    })()),
    /** Forget the record and its key. */
    clear: () => deleteDatabase(dbName()),
  };
}

/** Plain metadata stored next to a sealed blob is sealed too; only the key (an id the caller
 * chooses, never personal data) is readable. */
export type SealedBlobEntry<M> = { key: string; meta: M; blob: Blob };

/** Many AES-GCM sealed blobs with sealed metadata in one database under one non-extractable key:
 * voice drafts, demo contact photos and post media, anything with bytes. Keys are ids chosen by
 * the caller and must not contain personal data (chat ids, message ids, random ids). */
export function sealedBlobs<M = Record<string, unknown>>(name: string, label: string, options: { container?: string } = {}) {
  const dbName = () => secureDbName(name, options.container);
  const enc = new TextEncoder();
  const aadFor = (key: string, part: "meta" | "blob") => enc.encode(`${label}:${part}:${key}`);
  const open = () => openDb(dbName(), ["keys", "items"]);
  type Row = { meta: Sealed; blob: Sealed; type: string };

  async function decrypt(db: IDBDatabase, key: string, row: Row): Promise<SealedBlobEntry<M>> {
    const k = await storeKey(db, "blobs", false);
    if (!k) throw new Error("secure_store_key_missing");
    const meta = decodeJson<M>(new TextDecoder().decode(await unseal(k, aadFor(key, "meta"), row.meta)));
    const bytes = await unseal(k, aadFor(key, "blob"), row.blob);
    return { key, meta, blob: new Blob([bytes], { type: row.type }) };
  }

  return {
    get dbName() { return dbName(); },
    put: (key: string, meta: M, blob: Blob): Promise<void> => track((async () => {
      if (!secureStoreAvailable()) throw new Error("secure_store_unavailable");
      const bytes = await blob.arrayBuffer();
      const db = await open();
      try {
        const k = (await storeKey(db, "blobs", true))!;
        const row: Row = {
          meta: await seal(k, aadFor(key, "meta"), enc.encode(encodeJson(meta))),
          blob: await seal(k, aadFor(key, "blob"), bytes),
          type: blob.type,
        };
        await run(db, "items", "readwrite", (s) => void s.put(row, key));
      } finally {
        db.close();
      }
    })()),
    async get(key: string): Promise<SealedBlobEntry<M> | undefined> {
      if (!secureStoreAvailable()) return undefined;
      const db = await open();
      try {
        const row = await run<Row>(db, "items", "readonly", (s) => s.get(key));
        if (!row) return undefined;
        try {
          return await decrypt(db, key, row);
        } catch {
          await run(db, "items", "readwrite", (s) => void s.delete(key)).catch(() => {});
          return undefined;
        }
      } finally {
        db.close();
      }
    },
    /** Every entry (those that don't open are dropped). */
    async list(): Promise<SealedBlobEntry<M>[]> {
      if (!secureStoreAvailable()) return [];
      const db = await open();
      try {
        const keys = ((await run<IDBValidKey[]>(db, "items", "readonly", (s) => s.getAllKeys())) ?? []).map(String);
        const out: SealedBlobEntry<M>[] = [];
        for (const key of keys) {
          const row = await run<Row>(db, "items", "readonly", (s) => s.get(key));
          if (!row) continue;
          try {
            out.push(await decrypt(db, key, row));
          } catch {
            await run(db, "items", "readwrite", (s) => void s.delete(key)).catch(() => {});
          }
        }
        return out;
      } finally {
        db.close();
      }
    },
    delete: (key: string): Promise<void> => track((async () => {
      if (!secureStoreAvailable()) return;
      const db = await open();
      try {
        await run(db, "items", "readwrite", (s) => void s.delete(key));
      } finally {
        db.close();
      }
    })()),
    /** Forget every entry and the key. */
    clear: () => deleteDatabase(dbName()),
  };
}

/** Remove every secure database of one container (an account removed from this browser). The
 * legacy container "" is removed by wipeDevice (privacy/device-data.ts). */
export async function clearContainer(container: string): Promise<string[]> {
  if (!container || typeof indexedDB === "undefined" || !indexedDB.databases) return [];
  secureDbName(`${SECURE_PREFIX}check`, container);
  const suffix = `@${container}`;
  const names = (await indexedDB.databases()).map((d) => d.name ?? "").filter((n) => n.startsWith(SECURE_PREFIX) && n.endsWith(suffix));
  await Promise.all(names.map(deleteDatabase));
  return names;
}

/** A structured value (JSON plus Blobs, ArrayBuffers and typed arrays anywhere inside) packed
 * into one Blob: [u32 JSON length][JSON with `{ $part, kind, type }` placeholders][parts]. */
export async function packValue(value: unknown): Promise<Blob> {
  const parts: BlobPart[] = [];
  const sizes: number[] = [];
  const json = JSON.stringify(value, function (this: unknown, key: string, v: unknown) {
    const raw = (this as Record<string, unknown>)[key];
    if (raw instanceof Blob) {
      parts.push(raw); sizes.push(raw.size);
      return { $part: parts.length - 1, kind: "blob", type: raw.type, name: raw instanceof File ? raw.name : undefined };
    }
    if (raw instanceof ArrayBuffer) {
      parts.push(raw); sizes.push(raw.byteLength);
      return { $part: parts.length - 1, kind: "buffer" };
    }
    if (ArrayBuffer.isView(raw)) {
      const bytes = new Uint8Array(raw.buffer, raw.byteOffset, raw.byteLength).slice();
      parts.push(bytes); sizes.push(bytes.byteLength);
      return { $part: parts.length - 1, kind: raw instanceof Uint8Array ? "u8" : "view" };
    }
    return v;
  }) ?? "null";
  const head = new TextEncoder().encode(JSON.stringify({ json, sizes }));
  const len = new Uint8Array(4);
  new DataView(len.buffer).setUint32(0, head.byteLength);
  return new Blob([len, head, ...parts]);
}

export async function unpackValue<T>(blob: Blob): Promise<T> {
  const len = new DataView(await blob.slice(0, 4).arrayBuffer()).getUint32(0);
  const { json, sizes } = JSON.parse(await blob.slice(4, 4 + len).text()) as { json: string; sizes: number[] };
  const parts: Blob[] = [];
  let at = 4 + len;
  for (const size of sizes) { parts.push(blob.slice(at, at + size)); at += size; }
  const buffers = await Promise.all(parts.map((p) => p.arrayBuffer()));
  return JSON.parse(json, (_key, v: unknown) => {
    if (!v || typeof v !== "object" || typeof (v as { $part?: unknown }).$part !== "number") return v;
    const { $part, kind, type, name } = v as { $part: number; kind: string; type?: string; name?: string };
    const bytes = buffers[$part];
    if (kind === "blob") return name !== undefined && typeof File !== "undefined" ? new File([bytes], name, { type }) : new Blob([bytes], { type });
    if (kind === "buffer") return bytes;
    return new Uint8Array(bytes);
  }) as T;
}

/** Sealed structured values by key (drafts with their media): `sealedBlobs` plus packValue. */
export function sealedValues<T>(name: string, label: string, options: { container?: string } = {}) {
  const blobs = sealedBlobs<{ v: 1 }>(name, label, options);
  return {
    get dbName() { return blobs.dbName; },
    put: (key: string, value: T) => track(packValue(value).then((packed) => blobs.put(key, { v: 1 }, packed))),
    async get(key: string): Promise<T | undefined> {
      const entry = await blobs.get(key);
      return entry ? unpackValue<T>(entry.blob) : undefined;
    },
    async list(): Promise<{ key: string; value: T }[]> {
      return Promise.all((await blobs.list()).map(async (e) => ({ key: e.key, value: await unpackValue<T>(e.blob) })));
    },
    delete: (key: string) => blobs.delete(key),
    clear: () => blobs.clear(),
  };
}

/** Moves every record of an IndexedDB object store kept in clear by an older build into a sealed
 * store, then deletes the old database (also when moving fails: nothing stays in clear). */
export async function migrateClearDatabase(dbName: string, store: string, move: (key: string, value: unknown) => Promise<void>): Promise<void> {
  if (typeof indexedDB === "undefined" || !indexedDB.databases) return;
  try {
    if (!(await indexedDB.databases()).some((d) => d.name === dbName)) return;
    const rows = await new Promise<{ key: string; value: unknown }[]>((resolve, reject) => {
      const request = indexedDB.open(dbName);
      request.onerror = () => reject(request.error);
      request.onsuccess = () => {
        const db = request.result;
        if (!db.objectStoreNames.contains(store)) { db.close(); resolve([]); return; }
        const os = db.transaction(store, "readonly").objectStore(store);
        const keys = os.getAllKeys();
        const values = os.getAll();
        values.onsuccess = () => { db.close(); resolve(values.result.map((value, i) => ({ key: String(keys.result[i]), value }))); };
        values.onerror = () => { db.close(); reject(values.error); };
      };
    });
    if (secureStoreAvailable()) for (const row of rows) await move(row.key, row.value).catch(() => {});
  } catch {
    // Unreadable: dropped rather than left in clear.
  }
  await deleteDatabase(dbName);
}

/** Private values small enough for localStorage (a private name, the own coarse location, blocked
 * and catch-up ids, the demo state) kept sealed instead: one sealed row per key, loaded once before
 * the app's modules run (main.tsx), then read synchronously. A change seals only that key again
 * (coalesced per microtask, one transaction committed at once, over a connection and key kept
 * open), so a reload right after a change finds it. Values that older builds kept in clear
 * localStorage are moved in on the first load and removed there. */
export const PRIVATE_PREF_KEYS = [
  "socialhub-local-profile",
  "socialhub-own-location-v1",
  "socialhub-own-point-v1",
  "socialhub-blocked-people",
  "socialhub-catch-up-state",
  "socialhub-event-reminders",
  "socialhub-summaries-cancelled",
  // Which conference sessions this person starred and was told about (lib/conference-notices.ts).
  "socialhub.conference-notices",
  // Check-ins (lib/checkin-state.ts, lib/demo-checkins.ts): spaces dismissed today, own demo check-ins.
  "socialhub-checkin-dismissed",
  "socialhub-demo-checkins",
  // "You're meeting here" on the code screen: the place chosen for this evening (lib/met-context.ts).
  "socialhub-own-meeting",
  // People just scanned and the text not sent to them yet (lib/scan-chats.ts).
  "socialhub-scanned-v1",
  // Lockdown mode on this device (lib/lockdown.ts): its presence alone would be a trace.
  "socialhub-lockdown-v1",
  // Settings → Appearance → Default maps app (lib/maps-app.ts).
  "socialhub-maps-app",
  // Home (lib/home): what it last showed, which posts were seen there, and the interests picked there.
  "socialhub-home-v1",
  "socialhub-home-seen-v1",
  "socialhub-home-picks-v1",
  // Events joined without an account (lib/guest-joins.ts).
  "socialhub-guest-joins-v1",
  // The public demo build (fixtures, but people type their own contacts, notes and places into it).
  "socialhub-ui-demo-v1",
  "socialhub.demoOwnProfile",
  "socialhub.demoOwnBirthday",
  "socialhub.demo.scheduled-messages",
  "socialhub-demo-moderation-v1",
] as const;
export type PrivatePrefKey = (typeof PRIVATE_PREF_KEYS)[number];

const PREFS_NAME = "socialhub-private-prefs-v2";
/** The first build of this store (19 Dec 2026, never released) kept every value in one record. */
const PREFS_V1 = "socialhub-private-prefs-v1";
type PrefsV1Record = { v: number; account: string; savedAt: string; values: Record<string, string> };
const prefsAad = (key: string) => new TextEncoder().encode(`socialhub-private-prefs:${key}`);

let prefsValues: Record<string, string> = {};
let prefsDbName = "";
let prefsConnection: Promise<IDBDatabase> | null = null;
let prefsKey: Promise<CryptoKey> | null = null;
let prefsWrite: Promise<void> = Promise.resolve();
const prefsDirty = new Set<string>();
let prefsScheduled = false;

function prefsDb(): Promise<IDBDatabase> {
  return prefsConnection ??= openDb(prefsDbName, ["keys", "items"]).then((db) => {
    // Deleted elsewhere (device wipe, another tab): let go, the next write opens it again.
    const forget = () => { db.close(); if (prefsConnection === current) { prefsConnection = null; prefsKey = null; } };
    const current = prefsConnection;
    db.onversionchange = forget;
    db.onclose = forget;
    return db;
  }, (error) => {
    prefsConnection = null;
    throw error;
  });
}

async function closePrefs() {
  const connection = prefsConnection;
  prefsConnection = null;
  prefsKey = null;
  (await connection?.catch(() => null))?.close();
}

/** Load (and migrate) the sealed values of a container before anything reads them. */
export async function loadPrivatePrefs(container = ""): Promise<void> {
  await closePrefs();
  prefsDbName = secureDbName(PREFS_NAME, container);
  prefsValues = {};
  prefsDirty.clear();
  if (secureStoreAvailable()) {
    try {
      const db = await prefsDb();
      const key = await storeKey(db, "prefs", false);
      const rows = await new Promise<{ key: string; sealed: Sealed }[]>((resolve, reject) => {
        const store = db.transaction("items", "readonly").objectStore("items");
        const keys = store.getAllKeys();
        const values = store.getAll();
        values.onsuccess = () => resolve(values.result.map((sealed: Sealed, i) => ({ key: String(keys.result[i]), sealed })));
        values.onerror = () => reject(values.error);
      });
      const unreadable: string[] = [];
      for (const row of rows) {
        try {
          if (!key) throw new Error("secure_store_key_missing");
          prefsValues[row.key] = new TextDecoder().decode(await unseal(key, prefsAad(row.key), row.sealed));
        } catch {
          unreadable.push(row.key);
        }
      }
      if (unreadable.length) await run(db, "items", "readwrite", (s) => { for (const k of unreadable) s.delete(k); }).catch(() => {});
    } catch {
      /* Storage blocked: values last for this visit. */
    }
    // The never-released single-record format of this store.
    try {
      if (indexedDB.databases && (await indexedDB.databases()).some((d) => d.name === secureDbName(PREFS_V1, container))) {
        const old = sealedRecord<PrefsV1Record>(PREFS_V1, "socialhub-private-prefs", 1, { container });
        for (const [k, v] of Object.entries((await old.load())?.values ?? {})) {
          if (!(k in prefsValues)) { prefsValues[k] = v; prefsDirty.add(k); }
        }
        await old.clear();
      }
    } catch { /* dropped rather than kept */ }
  }
  if (!container && typeof localStorage !== "undefined") {
    for (const key of PRIVATE_PREF_KEYS) {
      try {
        const old = localStorage.getItem(key);
        if (old === null) continue;
        // A value in clear was written after the sealed one (an older build, or a test seeding it).
        prefsValues[key] = old;
        prefsDirty.add(key);
        localStorage.removeItem(key);
      } catch { /* storage blocked */ }
    }
  }
  if (prefsDirty.size) await flushPrivatePrefs();
}

function schedulePrefsSave(key: string) {
  prefsDirty.add(key);
  if (prefsScheduled) return;
  prefsScheduled = true;
  queueMicrotask(() => void flushPrivatePrefs());
}

async function writeDirtyPrefs(): Promise<void> {
  prefsScheduled = false;
  if (!prefsDirty.size || !prefsDbName || !secureStoreAvailable()) return;
  const changes = [...prefsDirty].map((key) => [key, key in prefsValues ? prefsValues[key] : null] as const);
  prefsDirty.clear();
  try {
    const db = await prefsDb();
    const key = await (prefsKey ??= storeKey(db, "prefs", true).then((k) => k!));
    const encoder = new TextEncoder();
    const sealed = await Promise.all(changes.map(async ([name, value]) =>
      [name, value === null ? null : await seal(key, prefsAad(name), encoder.encode(value))] as const));
    await run(db, "items", "readwrite", (s) => {
      for (const [name, row] of sealed) {
        if (row) s.put(row, name);
        else s.delete(name);
      }
    });
  } catch {
    prefsKey = null;
    // Not stored (storage full or blocked): try again with the next change; kept for this visit.
    for (const [name] of changes) prefsDirty.add(name);
  }
}

if (typeof window !== "undefined") {
  // Leaving or hiding the page: seal pending changes now.
  const now = () => { if (prefsDirty.size) void flushPrivatePrefs(); };
  window.addEventListener("pagehide", now);
  document.addEventListener("visibilitychange", () => { if (document.visibilityState === "hidden") now(); });
}

/** Seal pending changes now (in order after any write in progress). */
export function flushPrivatePrefs(): Promise<void> {
  prefsWrite = prefsWrite.then(writeDirtyPrefs, writeDirtyPrefs);
  return prefsWrite;
}

/** Tests (VITE_SOCIALHUB_TEST builds only) read sealed values the way they read localStorage. */
export function exposePrivatePrefsForTests() {
  const hooks = globalThis as { __shStored?: (key: string) => string | null; __shFlush?: () => Promise<void> };
  hooks.__shStored = (key) =>
    (PRIVATE_PREF_KEYS as readonly string[]).includes(key) ? privatePrefs.get(key as PrivatePrefKey) : localStorage.getItem(key);
  // Sealing is asynchronous (WebCrypto): a test that reloads right after a change waits for it,
  // including a change saved after a sealed blob (a contact photo, then the contact).
  hooks.__shFlush = async () => {
    for (let round = 0; round < 20; round++) {
      await Promise.allSettled([...pendingWrites]);
      await new Promise((resolve) => setTimeout(resolve, 0));
      await flushPrivatePrefs();
      if (!pendingWrites.size && !prefsDirty.size) return;
    }
  };
}

export const privatePrefs = {
  get: (key: PrivatePrefKey): string | null => (key in prefsValues ? prefsValues[key] : null),
  set(key: PrivatePrefKey, value: string) {
    prefsValues[key] = value;
    schedulePrefsSave(key);
  },
  remove(key: PrivatePrefKey) {
    if (!(key in prefsValues)) return;
    delete prefsValues[key];
    schedulePrefsSave(key);
  },
  /** Sign-out and account deletion: forget every value and the sealed store. */
  async clear() {
    prefsValues = {};
    prefsDirty.clear();
    await prefsWrite.catch(() => {});
    await closePrefs();
    if (prefsDbName) await deleteDatabase(prefsDbName);
  },
};
