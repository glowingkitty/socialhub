/**
 * Offline: the newest posts, events and spaces as this browser last showed them (docs/specs/offline.md;
 * Apple kit FeedCache.swift).
 *
 * - What: the 10 newest feed posts and the card-sized media already decrypted here, the first 20
 *   upcoming events and the first 50 spaces (saved first), as the core returned them. Recent
 *   photo renditions share a separate byte limit within the same record. Nothing that
 *   isn't already decrypted on this device, and nothing is sent anywhere.
 * - How: one AES-GCM sealed record in IndexedDB `socialhub-feed-v1` under a non-extractable key
 *   (the chat list's `sealedRecord`). Each save replaces the record, so older items leave the
 *   device as soon as a newer feed arrives.
 * - Also the events you answered or host, kept after they end ("Past", event-history.ts; at most
 *   200, newest first): the server only lists events until they end.
 * - Cleared on sign-out, account deletion and "Remove this device's data" (wipeDevice deletes every
 *   `socialhub*` database) and when the core opens another account or none.
 */
import { sealedRecord } from "./chat-list-cache";
import type { RemoteMediaPart } from "../demo-post-store";

export const FEED_DB = "socialhub-feed-v1";
export const FEED_POST_LIMIT = 10;
export const FEED_EVENT_LIMIT = 20;
export const FEED_SPACE_LIMIT = 50;
export const FEED_AVATAR_LIMIT = 128 * 1024;
/** Media beyond this many bytes stays out (cards then show their placeholder offline). */
const MEDIA_BUDGET = 24 * 1024 * 1024;

export type FeedSnapshot<P = unknown, E = unknown, S = unknown> = {
  v: number; account: string; savedAt: string;
  posts: P[]; events: E[]; spaces: S[];
  /** Card media: `${id}/${index}/${part}` → bytes. */
  media: Record<string, Uint8Array>;
  avatars?: Record<string, { bytes: Uint8Array; ai: boolean; key?: string }>;
  /** Events you answered or host, kept after they end for "Past" (event-history.ts). */
  history?: unknown[];
};

const store = sealedRecord<FeedSnapshot>(FEED_DB, "socialhub-feed", 1);
export const loadFeed = () => store.load();
export function clearFeed() {
  cancelFeedSave();
  cacheGeneration += 1;
  media.clear();
  loading.clear();
  mediaBytes = 0;
  writes = writes.then(() => store.clear());
  return writes;
}

/** Card media decrypted in this tab (for the next save) or restored from the sealed feed. */
const media = new Map<string, Uint8Array>();
const loading = new Map<string, Promise<ArrayBuffer>>();
let mediaBytes = 0;
let cacheGeneration = 0;
const key = (id: string, version: string, index: number, part: RemoteMediaPart) => `${id}/${version}/${index}/${part}`;

function rememberMedia(id: string, bytes: Uint8Array) {
  if (bytes.byteLength > MEDIA_BUDGET) return;
  mediaBytes -= media.get(id)?.byteLength ?? 0;
  media.delete(id);
  media.set(id, bytes);
  mediaBytes += bytes.byteLength;
  for (const [old, value] of media) {
    if (mediaBytes <= MEDIA_BUDGET) break;
    media.delete(old);
    mediaBytes -= value.byteLength;
  }
}

/** A post's media loader that answers from this device first and keeps what the core decrypts. */
export function cachedMediaLoader(
  id: string, version: string, cacheFull: (index: number) => boolean,
  load: (index: number, part: RemoteMediaPart) => Promise<ArrayBuffer>,
) {
  return async (index: number, part: RemoteMediaPart): Promise<ArrayBuffer> => {
    if (part === "document" || (part === "full" && !cacheFull(index))) return load(index, part);
    const cacheKey = key(id, version, index, part);
    const hit = media.get(cacheKey);
    if (hit) {
      rememberMedia(cacheKey, hit);
      return hit.slice().buffer;
    }
    let pending = loading.get(cacheKey);
    if (!pending) {
      const generation = cacheGeneration;
      pending = load(index, part).then((bytes) => {
        if (generation === cacheGeneration) rememberMedia(cacheKey, new Uint8Array(bytes.slice(0)));
        return bytes;
      }).finally(() => {
        if (generation === cacheGeneration) loading.delete(cacheKey);
      });
      loading.set(cacheKey, pending);
    }
    return (await pending).slice(0);
  };
}

/** The sealed feed's media for the loader (restore). */
export function restoreFeedMedia(snapshot: FeedSnapshot) {
  for (const [k, bytes] of Object.entries(snapshot.media)) {
    if (!media.has(k) && mediaBytes + bytes.byteLength <= MEDIA_BUDGET) rememberMedia(k, bytes);
  }
}

/** The newest set only (posts newest first, saved spaces first) with the media it shows. */
export function makeFeedSnapshot<P extends { id: string }, E extends { id: string }, S extends { saved?: boolean }>(
  account: string, posts: P[], events: E[], spaces: S[],
): Omit<FeedSnapshot<P, E, S>, "v" | "savedAt"> {
  const keptPosts = posts.slice(0, FEED_POST_LIMIT);
  const keptEvents = events.slice(0, FEED_EVENT_LIMIT);
  const keptSpaces = [...spaces.filter((s) => s.saved), ...spaces.filter((s) => !s.saved)].slice(0, FEED_SPACE_LIMIT);
  const kept: Record<string, Uint8Array> = {};
  let used = 0;
  for (const [k, bytes] of [...media].reverse()) {
    if (used + bytes.byteLength > MEDIA_BUDGET) continue;
    used += bytes.byteLength;
    kept[k] = bytes;
  }
  return { account, posts: keptPosts, events: keptEvents, spaces: keptSpaces, media: kept };
}

let saveTimer: ReturnType<typeof setTimeout> | undefined;
let saveRevision = 0;
let writes = Promise.resolve();
/** Sealed again a moment after the feed, events, spaces or their media changed. */
export function scheduleFeedSave(build: () => Promise<Omit<FeedSnapshot, "v" | "savedAt"> | null>) {
  clearTimeout(saveTimer);
  const revision = ++saveRevision;
  saveTimer = setTimeout(() => {
    void build().then((snapshot) => {
      if (!snapshot || revision !== saveRevision) return;
      writes = writes.then(async () => {
        if (revision === saveRevision) await store.save(snapshot);
      }).catch(() => {});
    }).catch(() => {});
  }, 450);
}

export function cancelFeedSave() {
  clearTimeout(saveTimer);
  saveRevision += 1;
}
