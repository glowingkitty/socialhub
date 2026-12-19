/**
 * Everything SocialHub keeps in this browser (docs/legal/data-inventory.md "On the device"):
 * read for the data export and wiped for "Delete account". Storage names are listed here once.
 */
import { DIAGNOSTICS_DB, stopDiagnosticsForDeviceWipe } from "#lib/diagnostics/log";
import { PRIVATE_PREF_KEYS, privatePrefs } from "#lib/secure-store";
import { storedPhotos } from "#lib/photo-store";
import { storedLocalPosts } from "#lib/demo-post-store";

/** IndexedDB databases the app creates (the encrypted device journal and the demo stores). */
export const DEVICE_DATABASES = ["socialhub-device-v1", "socialhub-device", "socialhub-ui-demo-photos", "socialhub-ui-demo-photos-v2", "socialhub-ui-demo-posts", "socialhub-ui-demo-posts-v2", "socialhub-share-v2", "socialhub-voice-drafts", "socialhub-voice-drafts-v2", "socialhub-post-draft", "socialhub-post-draft-v2", "socialhub-post-drafts", "socialhub-post-drafts-v2", "socialhub-reminders", "socialhub-notify", "socialhub-stickers", "socialhub-private-photo-license", "socialhub-chat-list-v1", "socialhub-media-v1", "socialhub-feed-v1", "socialhub-discovery-v1", "socialhub-own-photo-v1", "socialhub-private-prefs-v1", "socialhub-private-prefs-v2", DIAGNOSTICS_DB] as const;
/** Every localStorage / sessionStorage key the app writes starts with this. */
export const KEY_PREFIX = "socialhub";

function storageEntries(storage: Storage | undefined): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  if (!storage) return out;
  try {
    for (let i = 0; i < storage.length; i++) {
      const key = storage.key(i);
      if (!key?.startsWith(KEY_PREFIX)) continue;
      const raw = storage.getItem(key) ?? "";
      try {
        out[key] = JSON.parse(raw);
      } catch {
        out[key] = raw;
      }
    }
  } catch {
    /* Storage blocked: nothing to read. */
  }
  return out;
}

function openExisting(name: string, store: string): Promise<IDBDatabase | null> {
  return new Promise((resolve) => {
    let created = false;
    const request = indexedDB.open(name);
    request.onupgradeneeded = () => { created = true; };
    request.onsuccess = () => {
      const db = request.result;
      if (created || !db.objectStoreNames.contains(store)) {
        db.close();
        if (created) indexedDB.deleteDatabase(name);
        resolve(null);
      } else resolve(db);
    };
    request.onerror = () => resolve(null);
  });
}
/** All [key, value] pairs of one object store, or none when it does not exist. */
async function readStore<T>(name: string, store: string): Promise<[string, T][]> {
  if (typeof indexedDB === "undefined") return [];
  const db = await openExisting(name, store);
  if (!db) return [];
  try {
    return await new Promise((resolve, reject) => {
      const tx = db.transaction(store, "readonly");
      const keys = tx.objectStore(store).getAllKeys();
      const values = tx.objectStore(store).getAll();
      tx.oncomplete = () => resolve((keys.result as IDBValidKey[]).map((k, i) => [String(k), values.result[i] as T]));
      tx.onerror = () => reject(tx.error);
    });
  } finally {
    db.close();
  }
}

export interface LocalPostRecord {
  post: { id: string; [key: string]: unknown };
  media: { id: string; kind: "image" | "video"; file: Blob; thumbnail: Blob; width: number; height: number; duration?: number }[];
}
export interface DeviceSnapshot {
  localStorage: Record<string, unknown>;
  sessionStorage: Record<string, unknown>;
  contactPhotos: [string, Blob][];
  localPosts: LocalPostRecord[];
  /** The encrypted device journal exists (its content is exported through the core). */
  hasDeviceJournal: boolean;
}

export async function readDevice(): Promise<DeviceSnapshot> {
  const [photos, posts, journal] = await Promise.all([
    storedPhotos().catch(() => [] as [string, Blob][]),
    storedLocalPosts().then((rows) => rows.map((r) => [r.post.id, r as unknown as LocalPostRecord] as [string, LocalPostRecord]), () => [] as [string, LocalPostRecord][]),
    readStore<unknown>("socialhub-device-v1", "journal").catch(() => []),
  ]);
  // Private values are kept sealed (lib/secure-store.ts); the export shows them with the rest.
  const sealed: Record<string, unknown> = {};
  for (const key of PRIVATE_PREF_KEYS) {
    const raw = privatePrefs.get(key);
    if (raw === null) continue;
    try { sealed[key] = JSON.parse(raw); } catch { sealed[key] = raw; }
  }
  return {
    localStorage: { ...storageEntries(typeof localStorage === "undefined" ? undefined : localStorage), ...sealed },
    sessionStorage: storageEntries(typeof sessionStorage === "undefined" ? undefined : sessionStorage),
    contactPhotos: photos.filter(([, blob]) => blob instanceof Blob),
    localPosts: posts.map(([, record]) => record).filter((r) => r?.post?.id),
    hasDeviceJournal: journal.length > 0,
  };
}

function deleteDatabase(name: string): Promise<void> {
  return new Promise((resolve) => {
    const request = indexedDB.deleteDatabase(name);
    request.onsuccess = request.onerror = () => resolve();
    // Another tab holds it open: it closes when that tab reloads; do not hang the wipe.
    request.onblocked = () => setTimeout(resolve, 1500);
  });
}

/**
 * Remove every trace of SocialHub from this browser: storage keys, IndexedDB databases (keys,
 * journal, demo stores), Cache Storage and service workers (none are used today; cleared in
 * case a future version adds them). Returns what was removed.
 */
export async function wipeDevice(): Promise<{ keys: number; databases: string[] }> {
  await stopDiagnosticsForDeviceWipe();
  let keys = 0;
  for (const storage of [globalThis.localStorage, globalThis.sessionStorage]) {
    if (!storage) continue;
    try {
      const names = Array.from({ length: storage.length }, (_, i) => storage.key(i)).filter((k): k is string => !!k?.startsWith(KEY_PREFIX));
      for (const name of names) storage.removeItem(name);
      keys += names.length;
    } catch {
      /* Blocked storage holds nothing of ours. */
    }
  }
  await privatePrefs.clear();
  const databases = new Set<string>(DEVICE_DATABASES);
  if (typeof indexedDB !== "undefined") {
    try {
      for (const db of (await indexedDB.databases?.()) ?? []) if (db.name?.startsWith(KEY_PREFIX)) databases.add(db.name);
    } catch {
      /* `databases()` is missing in older browsers: the known names are enough. */
    }
    await Promise.all([...databases].map(deleteDatabase));
  }
  try {
    if (typeof caches !== "undefined") for (const name of await caches.keys()) await caches.delete(name);
  } catch {
    /* No Cache Storage. */
  }
  try {
    for (const registration of (await navigator.serviceWorker?.getRegistrations?.()) ?? []) await registration.unregister();
  } catch {
    /* No service workers. */
  }
  return { keys, databases: [...databases] };
}
