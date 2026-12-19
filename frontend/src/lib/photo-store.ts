/**
 * Browser-local contact photos in IndexedDB (UI prototype; sealed at rest, no sync).
 * Object URLs are cached so cards can render synchronously; a finished load
 * notifies React through the shared store's change signal.
 */
import { changed } from "./store";
import { migrateClearDatabase, sealedBlobs } from "./secure-store";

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

// Sealed at rest (lib/secure-store.ts). Builds before 19 Dec 2026 kept the photos in clear in
// `socialhub-ui-demo-photos`; they are moved in once and that database is deleted.
const photos = sealedBlobs<{ v: 1 }>("socialhub-ui-demo-photos-v2", "socialhub-ui-demo-photo");
const migrated = migrateClearDatabase(DB_NAME, STORE, async (id, value) => {
  const record = value as Blob | PhotoRecord;
  const blob = record instanceof Blob ? record : record?.bytes instanceof ArrayBuffer ? new Blob([record.bytes], { type: record.mime }) : undefined;
  if (blob) await photos.put(id, { v: 1 }, blob);
});

/** Every kept photo (the data export). */
export async function storedPhotos(): Promise<[string, Blob][]> {
  await migrated;
  return (await photos.list()).map((entry) => [entry.key, entry.blob]);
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
  await migrated;
  await photos.put(id, { v: 1 }, blob);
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
    await migrated;
    await photos.delete(id);
  } catch {
    // Storage may be unavailable; the reference is already gone from the contact.
  }
}

export async function clearPhotos() {
  for (const url of urls.values()) URL.revokeObjectURL(url);
  urls.clear();
  missing.clear();
  try {
    await migrated;
    await photos.clear();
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
  const load: Promise<Blob | undefined> = CORE_PHOTO.test(id) && coreLoader ? coreLoader(id) : migrated.then(() => photos.get(id)).then((entry) => entry?.blob);
  load
    .then((blob) => {
      const source = blob instanceof Blob ? blob : undefined;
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
