/**
 * The unfinished post of this browser (real backend): text, audience, location choice and the
 * processed media (all variants and keyframes), kept in IndexedDB so closing the tab mid-draft or
 * mid-post loses nothing. Its own database, separate from the demo's local posts.
 */
import type { PreparedPostAudio } from "./post-audio";
import type { PublishAudience } from "./backend/types";
import { packPostMedia, unpackPostMedia, type StoredPostMedia } from "./stored-post-media";
import type { PreparedPostMedia } from "./demo-post-media";
import type { LocationChoice } from "./post-location";
import type { GeoPoint, MeetingPlace, PostLocation, PostPollDefinition } from "./types";

/**
 * An item the moderation check flagged in this draft: the SHA-256 hashes of its prepared bytes
 * (and of the chosen file), so attaching the same image again is caught on this device and it is
 * never sent again. Kept with the draft; gone when the draft is sent or discarded.
 */
export interface FlaggedMedia {
  hashes: string[];
  /** The attachment ids it was flagged as (this visit). */
  ids?: string[];
  category: string;
  reason: string;
}

export interface StoredPostDraft {
  text: string;
  audience: PublishAudience;
  /** The post location as it will be sent (null: none). Absent in drafts saved before the place picker. */
  location?: PostLocation | null;
  /** The place picked in the shared place picker, so editing reopens at it. */
  place?: MeetingPlace | null;
  /** Older drafts: the location choice and the device spot (named again on restore). */
  locationChoice?: LocationChoice;
  exactSpot?: GeoPoint | null;
  media: PreparedPostMedia[];
  audio?: PreparedPostAudio;
  includeAudio?: boolean;
  poll?: PostPollDefinition;
  /** Items the check flagged in this draft (content hashes only). */
  flagged?: FlaggedMedia[];
  savedAt: string;
}

const DB_NAME = "socialhub-post-draft";
const STORE = "drafts";
const KEY = "current";
/** Fired when the draft was discarded elsewhere (sign-out), so open composers clear too. */
export const POST_DRAFT_DISCARDED = "socialhub:post-draft-discarded";
let pending: Promise<unknown> = Promise.resolve();

function transact<T>(mode: IDBTransactionMode, action: (store: IDBObjectStore) => IDBRequest<T>, prepare?: () => Promise<void>): Promise<T> {
  const result = pending.then(async () => {
    await prepare?.();
    const db = await new Promise<IDBDatabase>((resolve, reject) => {
      const request = indexedDB.open(DB_NAME, 1);
      request.onupgradeneeded = () => request.result.createObjectStore(STORE);
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
    try {
      return await new Promise<T>((resolve, reject) => {
        const transaction = db.transaction(STORE, mode);
        const request = action(transaction.objectStore(STORE));
        transaction.oncomplete = () => resolve(request.result);
        transaction.onabort = () => reject(request.error ?? transaction.error);
      });
    } finally {
      db.close();
    }
  });
  pending = result.catch(() => {});
  return result;
}

type StoredAudio = Omit<PreparedPostAudio, "file"> & { bytes: ArrayBuffer };
type DraftRecord = Omit<StoredPostDraft, "media" | "audio"> & { media: StoredPostMedia[]; audio?: StoredAudio };

export async function loadPostDraft(): Promise<StoredPostDraft | null> {
  try {
    const draft = await transact<DraftRecord | undefined>("readonly", (store) => store.get(KEY));
    if (!draft || (!draft.text && !draft.media?.length && !draft.audio && !draft.poll)) return null;
    const { audio, ...rest } = draft;
    return {
      ...rest, media: (draft.media ?? []).map(unpackPostMedia),
      audio: audio && { id: audio.id, kind: audio.kind, duration: audio.duration, transcript: audio.transcript,
        file: new Blob([audio.bytes], { type: "audio/wav" }) },
    };
  } catch {
    return null;
  }
}

export function savePostDraft(draft: Omit<StoredPostDraft, "savedAt">) {
  let media: StoredPostMedia[] = draft.media;
  let audio: StoredAudio | undefined;
  const prepare = async () => {
    if (draft.media.some((item) => item.document)) media = await Promise.all(draft.media.map(packPostMedia));
    if (draft.audio) {
      const { file, ...metadata } = draft.audio;
      audio = { ...metadata, bytes: await file.arrayBuffer() };
    }
  };
  return transact("readwrite", (store) => store.put({ ...draft, media, audio, savedAt: new Date().toISOString() }, KEY), prepare).catch(() => {});
}

export function clearPostDraft() {
  return transact("readwrite", (store) => store.delete(KEY)).catch(() => {});
}

/** Sign-out: forget the draft and clear composers that show it. */
export async function discardPostDraft() {
  await clearPostDraft();
  window.dispatchEvent(new Event(POST_DRAFT_DISCARDED));
}
