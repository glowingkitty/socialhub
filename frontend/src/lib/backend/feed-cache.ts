/**
 * Offline: the newest posts, events and spaces as this browser last showed them (docs/specs/offline.md;
 * Apple kit FeedCache.swift).
 *
 * - What: the 10 newest feed posts and the card-sized media already decrypted here, the first 20
 *   upcoming events and the first 50 spaces (saved first), as the core returned them. Nothing that
 *   isn't already decrypted on this device, and nothing is sent anywhere.
 * - How: one AES-GCM sealed record in IndexedDB `socialhub-feed-v1` under a non-extractable key
 *   (the chat list's `sealedRecord`). Each save replaces the record, so older items leave the
 *   device as soon as a newer feed arrives.
 * - Cleared on sign-out, account deletion and "Remove this device's data" (wipeDevice deletes every
 *   `socialhub*` database) and when the core opens another account or none.
 */
import { sealedRecord } from "./chat-list-cache";
import type { RemoteMediaPart } from "../demo-post-store";

export const FEED_DB = "socialhub-feed-v1";
export const FEED_POST_LIMIT = 10;
export const FEED_EVENT_LIMIT = 20;
export const FEED_SPACE_LIMIT = 50;
/** Media beyond this many bytes stays out (cards then show their placeholder offline). */
const MEDIA_BUDGET = 12 * 1024 * 1024;

export type FeedSnapshot<P = unknown, E = unknown, S = unknown> = {
  v: number; account: string; savedAt: string;
  posts: P[]; events: E[]; spaces: S[];
  /** Card media: `${id}/${index}/${part}` → bytes. */
  media: Record<string, Uint8Array>;
};

const store = sealedRecord<FeedSnapshot>(FEED_DB, "socialhub-feed", 1);
export const loadFeed = () => store.load();
export const clearFeed = () => store.clear();

/** Card media decrypted in this tab (for the next save) or restored from the sealed feed. */
const media = new Map<string, Uint8Array>();
const key = (id: string, index: number, part: RemoteMediaPart) => `${id}/${index}/${part}`;

/** A post's media loader that answers from this device first and keeps what the core decrypts. */
export function cachedMediaLoader(id: string, load: (index: number, part: RemoteMediaPart) => Promise<ArrayBuffer>) {
  return async (index: number, part: RemoteMediaPart): Promise<ArrayBuffer> => {
    const hit = media.get(key(id, index, part));
    if (hit) return hit.slice().buffer;
    const bytes = await load(index, part);
    if (part !== "full") media.set(key(id, index, part), new Uint8Array(bytes.slice(0)));
    return bytes;
  };
}

/** The sealed feed's media for the loader (restore). */
export function restoreFeedMedia(snapshot: FeedSnapshot) {
  for (const [k, bytes] of Object.entries(snapshot.media)) if (!media.has(k)) media.set(k, bytes);
}

export function forgetFeedMedia() {
  media.clear();
}

/** The newest set only (posts newest first, saved spaces first) with the media it shows. */
export function makeFeedSnapshot<P extends { id: string }, E extends { id: string }, S extends { saved?: boolean }>(
  account: string, posts: P[], events: E[], spaces: S[],
): Omit<FeedSnapshot<P, E, S>, "v" | "savedAt"> {
  const keptPosts = posts.slice(0, FEED_POST_LIMIT);
  const keptEvents = events.slice(0, FEED_EVENT_LIMIT);
  const keptSpaces = [...spaces.filter((s) => s.saved), ...spaces.filter((s) => !s.saved)].slice(0, FEED_SPACE_LIMIT);
  const ids = new Set([...keptPosts, ...keptEvents].map((item) => item.id));
  const kept: Record<string, Uint8Array> = {};
  let used = 0;
  for (const [k, bytes] of media) {
    if (!ids.has(k.split("/")[0]) || used + bytes.byteLength > MEDIA_BUDGET) continue;
    used += bytes.byteLength;
    kept[k] = bytes;
  }
  return { account, posts: keptPosts, events: keptEvents, spaces: keptSpaces, media: kept };
}

let saveTimer: ReturnType<typeof setTimeout> | undefined;
/** Sealed again a moment after the feed, events, spaces or their media changed. */
export function scheduleFeedSave(build: () => Omit<FeedSnapshot, "v" | "savedAt"> | null) {
  clearTimeout(saveTimer);
  saveTimer = setTimeout(() => {
    const snapshot = build();
    if (snapshot) void store.save(snapshot).catch(() => {});
  }, 1500);
}

export function cancelFeedSave() {
  clearTimeout(saveTimer);
}
