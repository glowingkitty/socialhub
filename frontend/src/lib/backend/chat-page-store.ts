/** Durable materialized pages of the local Rust projection. Journal commits and page invalidation
 * share a transaction. The database index contains only opaque digests of account and cursor IDs. */
export type PageQuery = { id: string; limit: number; before?: string; after?: string; around?: string; pinned?: boolean; unreadAfter?: number; unreadFromDevice?: boolean; search?: string; related?: string[] };
export type Projection = { rows: unknown[]; validUntil: number | null; account: string };
export type SealedPage = { iv: Uint8Array<ArrayBuffer>; data: ArrayBuffer };
export const PAGE_REVISION = "chat-page-revision";

export function openDeviceDatabase(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open("socialhub-device-v1", 2);
    request.onupgradeneeded = () => {
      for (const name of ["journal", "keys", "pages"]) {
        if (!request.result.objectStoreNames.contains(name)) request.result.createObjectStore(name);
      }
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(new Error("journal_unavailable"));
  });
}

/** Older journals are a single sealed record. A v3 journal keeps each authenticated
 * ciphertext envelope at its integer slot in the same store as the small encrypted header. */
export function splitJournal(encoded: string): { header: string; pages: unknown[] } {
  const record = JSON.parse(encoded);
  if (record.v !== 3 || !Array.isArray(record.pages)) return { header: encoded, pages: [] };
  const { pages, ...header } = record;
  return { header: JSON.stringify({ ...header, detached_pages: true }), pages };
}

export async function loadWriterJournal(): Promise<string | undefined> {
  const db = await openDeviceDatabase();
  try {
    const tx = db.transaction("journal", "readonly");
    const store = tx.objectStore("journal");
    const head = store.get("record");
    let split: Record<string, unknown> | undefined;
    let pages: IDBRequest<unknown[]> | undefined;
    head.onsuccess = () => {
      if (!head.result) return;
      const header = JSON.parse(head.result);
      if (header.detached_pages === true) {
        delete header.detached_pages;
        split = header;
        pages = store.getAll(IDBKeyRange.bound(0, Number.MAX_SAFE_INTEGER));
      }
    };
    await finished(tx);
    return split && pages ? JSON.stringify({ ...split, pages: pages.result }) : head.result;
  } finally { db.close(); }
}

export async function pageSlot(account: string, query: PageQuery) {
  const descriptor = JSON.stringify([account, query.id, query.limit, query.before ?? null,
    query.after ?? null, query.around ?? null, query.pinned === true, query.unreadAfter ?? null, query.search ?? null, query.related ?? null,
    ...(query.unreadFromDevice ? ["unreadFromDevice"] : [])]);
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(descriptor)));
  return Array.from(digest, byte => byte.toString(16).padStart(2, "0")).join("");
}

const aad = (revision: string, slot: string) => new TextEncoder().encode(`socialhub-chat-page:1:${revision}:${slot}`);

export async function sealPage(projection: Projection, query: PageQuery, revision: string, key: CryptoKey) {
  if (!projection.validUntil || !projection.account || !projection.rows.length) return;
  const slot = await pageSlot(projection.account, query);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: aad(revision, slot) }, key,
    new TextEncoder().encode(JSON.stringify({ ...projection, savedAt: Date.now() })));
  return { slot, sealed: { data, iv } };
}

/** Read one indexed page. Recheck the epoch and journal revision after asynchronous decryption. */
export async function readPage(account: string, query: PageQuery, epoch: number) {
  const slot = await pageSlot(account, query);
  const db = await openDeviceDatabase();
  try {
    const tx = db.transaction(["pages", "keys"], "readonly");
    const keys = tx.objectStore("keys");
    const page = tx.objectStore("pages").get(slot);
    const revision = keys.get(PAGE_REVISION);
    const owner = keys.get("epoch");
    const key = keys.get("device");
    await finished(tx);
    if (owner.result !== epoch || !revision.result || !key.result || !page.result) return null;
    const { data, iv } = page.result as SealedPage;
    const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv, additionalData: aad(revision.result, slot) }, key.result, data);
    const decoded = JSON.parse(new TextDecoder().decode(plain)) as Projection & { savedAt: number };
    const check = db.transaction("keys", "readonly");
    const current = check.objectStore("keys").get(PAGE_REVISION);
    const holder = check.objectStore("keys").get("epoch");
    await finished(check);
    const now = Date.now();
    return holder.result === epoch && current.result === revision.result && decoded.account === account &&
      decoded.savedAt <= now && decoded.validUntil && now < decoded.validUntil ? decoded.rows : null;
  } finally { db.close(); }
}

export function finished(tx: IDBTransaction) {
  return new Promise<void>((resolve, reject) => {
    tx.oncomplete = () => resolve();
    tx.onerror = tx.onabort = () => reject(tx.error);
  });
}
