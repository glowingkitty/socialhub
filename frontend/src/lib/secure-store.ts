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
  });
}

async function storeKey(db: IDBDatabase, slot: string, create: boolean): Promise<CryptoKey | null> {
  const existing = await run<CryptoKey>(db, "keys", "readonly", (s) => s.get(slot));
  if (existing || !create) return existing ?? null;
  const fresh = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
  await run(db, "keys", "readwrite", (s) => void s.put(fresh, slot));
  return fresh;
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
  const dbName = secureDbName(name, options.container);
  const aad = new TextEncoder().encode(`${label}:${version}`);
  const open = () => openDb(dbName, ["keys", "lists"]);
  return {
    dbName,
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
    async save(record: Omit<T, "v" | "savedAt">): Promise<void> {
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
    },
    /** Forget the record and its key. */
    clear: () => deleteDatabase(dbName),
  };
}

/** Plain metadata stored next to a sealed blob is sealed too; only the key (an id the caller
 * chooses, never personal data) is readable. */
export type SealedBlobEntry<M> = { key: string; meta: M; blob: Blob };

/** Many AES-GCM sealed blobs with sealed metadata in one database under one non-extractable key:
 * voice drafts, demo contact photos and post media, anything with bytes. Keys are ids chosen by
 * the caller and must not contain personal data (chat ids, message ids, random ids). */
export function sealedBlobs<M = Record<string, unknown>>(name: string, label: string, options: { container?: string } = {}) {
  const dbName = secureDbName(name, options.container);
  const enc = new TextEncoder();
  const aadFor = (key: string, part: "meta" | "blob") => enc.encode(`${label}:${part}:${key}`);
  const open = () => openDb(dbName, ["keys", "items"]);
  type Row = { meta: Sealed; blob: Sealed; type: string };

  async function decrypt(db: IDBDatabase, key: string, row: Row): Promise<SealedBlobEntry<M>> {
    const k = await storeKey(db, "blobs", false);
    if (!k) throw new Error("secure_store_key_missing");
    const meta = decodeJson<M>(new TextDecoder().decode(await unseal(k, aadFor(key, "meta"), row.meta)));
    const bytes = await unseal(k, aadFor(key, "blob"), row.blob);
    return { key, meta, blob: new Blob([bytes], { type: row.type }) };
  }

  return {
    dbName,
    async put(key: string, meta: M, blob: Blob): Promise<void> {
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
    },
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
    async delete(key: string): Promise<void> {
      if (!secureStoreAvailable()) return;
      const db = await open();
      try {
        await run(db, "items", "readwrite", (s) => void s.delete(key));
      } finally {
        db.close();
      }
    },
    /** Forget every entry and the key. */
    clear: () => deleteDatabase(dbName),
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
