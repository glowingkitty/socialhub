/**
 * Browser-local contact photos in IndexedDB (UI prototype; no encryption or sync).
 * Object URLs are cached so cards can render synchronously; a finished load
 * notifies React through the shared store's change signal.
 */
import { changed } from "./store";

const DB_NAME = "socialhub-ui-demo-photos";
const STORE = "photos";
const MAX_SIDE = 1024;
const CORE_PHOTO = /^core(?:-background)?:/;
type PhotoRecord = { bytes: ArrayBuffer; mime: string };
const urls = new Map<string, string>();
const loading = new Set<string>();
const missing = new Set<string>();
/** Real test build: `core:` photo ids are fetched and decrypted by the core (memory only). */
let coreLoader: ((id: string) => Promise<Blob | undefined>) | null = null;
export function setPhotoLoader(loader: (id: string) => Promise<Blob | undefined>) {
  coreLoader = loader;
}

function open(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB_NAME, 1);
    request.onupgradeneeded = () => request.result.createObjectStore(STORE);
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}
async function run<T>(mode: IDBTransactionMode, action: (store: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  const db = await open();
  try {
    return await new Promise<T>((resolve, reject) => {
      const transaction = db.transaction(STORE, mode);
      const request = action(transaction.objectStore(STORE));
      transaction.oncomplete = () => resolve(request.result);
      transaction.onerror = () => reject(request.error ?? transaction.error);
      transaction.onabort = () => reject(transaction.error);
    });
  } finally {
    db.close();
  }
}

/** Downscale a picked/captured image to a JPEG of at most 1024 px per side. */
export async function preparePhoto(file: Blob): Promise<Blob> {
  const bitmap = await createImageBitmap(file);
  try {
    const scale = Math.min(1, MAX_SIDE / Math.max(bitmap.width, bitmap.height));
    const canvas = document.createElement("canvas");
    canvas.width = Math.round(bitmap.width * scale);
    canvas.height = Math.round(bitmap.height * scale);
    canvas.getContext("2d")!.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    return await new Promise<Blob>((resolve, reject) =>
      canvas.toBlob((blob) => (blob ? resolve(blob) : reject(new Error("encode"))), "image/jpeg", 0.85),
    );
  } finally {
    bitmap.close();
  }
}

export async function putPhoto(blob: Blob): Promise<string> {
  const id = crypto.randomUUID();
  try {
    await run("readwrite", (store) => store.put(blob, id));
  } catch (error) {
    // WebKit can reject Blob/File writes in some browser storage contexts. Keep the same bytes.
    if (error instanceof DOMException && error.name === "QuotaExceededError") throw error;
    const record = { bytes: await blob.arrayBuffer(), mime: blob.type };
    await run("readwrite", (store) => store.put(record, id));
  }
  urls.set(id, URL.createObjectURL(blob));
  missing.delete(id);
  changed();
  return id;
}

export async function deletePhoto(id: string) {
  const url = urls.get(id);
  if (url) URL.revokeObjectURL(url);
  urls.delete(id);
  if (CORE_PHOTO.test(id)) return;
  try {
    await run("readwrite", (store) => store.delete(id));
  } catch {
    // Storage may be unavailable; the reference is already gone from the contact.
  }
}

export async function clearPhotos() {
  for (const url of urls.values()) URL.revokeObjectURL(url);
  urls.clear();
  missing.clear();
  try {
    await run("readwrite", (store) => store.clear());
  } catch {
    // Nothing stored or storage unavailable.
  }
}

/** Cached object URL for a stored photo; starts loading it on first request. */
export function photoUrl(id: string | undefined): string | undefined {
  if (!id || typeof indexedDB === "undefined") return undefined;
  const cached = urls.get(id);
  if (cached || loading.has(id) || missing.has(id)) return cached;
  loading.add(id);
  const load = CORE_PHOTO.test(id) && coreLoader ? coreLoader(id) : run<Blob | PhotoRecord | undefined>("readonly", (store) => store.get(id));
  load
    .then((blob) => {
      const source = blob instanceof Blob ? blob
        : blob?.bytes instanceof ArrayBuffer ? new Blob([blob.bytes], { type: blob.mime }) : undefined;
      if (source) urls.set(id, URL.createObjectURL(source));
      else {
        missing.add(id);
        if (blob !== undefined && !CORE_PHOTO.test(id)) {
          console.info("Unreadable local contact photo removed.");
          void deletePhoto(id);
        }
      }
    })
    .catch(() => missing.add(id))
    .finally(() => {
      loading.delete(id);
      changed();
    });
  return undefined;
}
