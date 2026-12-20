import type { Page } from "@playwright/test";

/**
 * Private data at rest (AGENTS.md "Private data at rest"): the names of every browser store
 * (localStorage, sessionStorage, IndexedDB, Cache Storage) whose stored bytes contain `needle` in
 * clear. Blobs, ArrayBuffers and typed arrays are read as UTF-8 and Latin-1, strings as is; sealed
 * stores (lib/secure-store.ts) never match.
 */
export function plaintextAt(page: Page, needle: string): Promise<string[]> {
  return page.evaluate(async (needle) => {
    const hits = new Set<string>();
    const latin1 = (bytes: Uint8Array) => { let s = ""; for (const b of bytes) s += String.fromCharCode(b); return s; };
    const contains = async (value: unknown, seen = new Set<unknown>()): Promise<boolean> => {
      if (value == null) return false;
      if (typeof value === "string") return value.includes(needle);
      if (typeof value !== "object" || seen.has(value)) return false;
      seen.add(value);
      if (value instanceof Blob) {
        const bytes = new Uint8Array(await value.arrayBuffer());
        return new TextDecoder().decode(bytes).includes(needle) || latin1(bytes).includes(needle);
      }
      if (value instanceof ArrayBuffer || ArrayBuffer.isView(value)) {
        const bytes = value instanceof ArrayBuffer ? new Uint8Array(value) : new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
        return new TextDecoder().decode(bytes).includes(needle) || latin1(bytes).includes(needle);
      }
      if (value instanceof CryptoKey) return false;
      for (const child of value instanceof Map ? value.values() : Object.values(value)) if (await contains(child, seen)) return true;
      return false;
    };
    for (const [label, storage] of [["localStorage", localStorage], ["sessionStorage", sessionStorage]] as const) {
      for (let i = 0; i < storage.length; i++) {
        const key = storage.key(i)!;
        if (key.includes(needle) || storage.getItem(key)?.includes(needle)) hits.add(`${label}:${key}`);
      }
    }
    for (const { name } of await indexedDB.databases()) {
      if (!name) continue;
      const db = await new Promise<IDBDatabase | null>((resolve) => {
        const request = indexedDB.open(name);
        request.onsuccess = () => resolve(request.result);
        request.onerror = () => resolve(null);
      });
      if (!db) continue;
      for (const store of Array.from(db.objectStoreNames)) {
        const values = await new Promise<unknown[]>((resolve) => {
          const read = db.transaction(store).objectStore(store).getAll();
          read.onsuccess = () => resolve(read.result);
          read.onerror = () => resolve([]);
        });
        for (const value of values) if (await contains(value)) { hits.add(`indexedDB:${name}/${store}`); break; }
      }
      db.close();
    }
    if (typeof caches !== "undefined") {
      for (const cacheName of await caches.keys()) {
        const cache = await caches.open(cacheName);
        for (const request of await cache.keys()) {
          const response = await cache.match(request);
          if (request.url.includes(needle) || (response && (await response.clone().text()).includes(needle))) { hits.add(`cache:${cacheName}`); break; }
        }
      }
    }
    return [...hits];
  }, needle);
}
