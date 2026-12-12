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
  /** The synced draft this is (account drafts, docs/specs/posting.md "Drafts") and its revision. */
  draftId?: string;
  revision?: number;
  savedAt: string;
}

const DB_NAME = "socialhub-post-draft";
const STORE = "drafts";
const KEY = "current";
/** Fired when the draft was discarded elsewhere (sign-out), so open composers clear too. */
export const POST_DRAFT_DISCARDED = "socialhub:post-draft-discarded";
let pending: Promise<unknown> = Promise.resolve();

function transact<T>(mode: IDBTransactionMode, action: (store: IDBObjectStore) => IDBRequest<T>, prepare?: () => Promise<void>, name = DB_NAME): Promise<T> {
  const result = pending.then(async () => {
    await prepare?.();
    const db = await new Promise<IDBDatabase>((resolve, reject) => {
      const request = indexedDB.open(name, 1);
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

function unpackDraft(draft: DraftRecord): StoredPostDraft {
  const { audio, ...rest } = draft;
  return {
    ...rest, media: (draft.media ?? []).map(unpackPostMedia),
    audio: audio && { id: audio.id, kind: audio.kind, duration: audio.duration, transcript: audio.transcript,
      file: new Blob([audio.bytes], { type: "audio/wav" }) },
  };
}
const empty = (draft: { text: string; media?: unknown[]; audio?: unknown; poll?: unknown }) => !draft.text && !draft.media?.length && !draft.audio && !draft.poll;

export async function loadPostDraft(): Promise<StoredPostDraft | null> {
  try {
    const draft = await transact<DraftRecord | undefined>("readonly", (store) => store.get(KEY));
    if (!draft || empty(draft)) return null;
    return unpackDraft(draft);
  } catch {
    return null;
  }
}

/** Bytes of a draft as IndexedDB keeps them (some WebKit contexts reject Blobs). */
function packDraft(draft: Omit<StoredPostDraft, "savedAt">) {
  let media: StoredPostMedia[] = draft.media;
  let audio: StoredAudio | undefined;
  const prepare = async () => {
    if (draft.media.some((item) => item.document)) media = await Promise.all(draft.media.map(packPostMedia));
    if (draft.audio) {
      const { file, ...metadata } = draft.audio;
      audio = { ...metadata, bytes: await file.arrayBuffer() };
    }
  };
  return { prepare, record: () => ({ ...draft, media, audio, savedAt: new Date().toISOString() }) };
}

/**
 * The demo's (and a guest's) drafts: several unfinished posts kept in this browser only, the
 * local stand-in for an account's synced drafts (docs/specs/posting.md "Drafts").
 */
const LOCAL_DRAFTS = "socialhub-post-drafts";
export const localDrafts = {
  async list(): Promise<(StoredPostDraft & { draftId: string })[]> {
    const all = await transact<DraftRecord[]>("readonly", (store) => store.getAll(), undefined, LOCAL_DRAFTS).catch(() => []);
    return all.filter((d) => d.draftId && !empty(d)).map((d) => ({ ...unpackDraft(d), draftId: d.draftId! }))
      .sort((a, b) => b.savedAt.localeCompare(a.savedAt));
  },
  async save(id: string | undefined, revision: number, draft: Omit<StoredPostDraft, "savedAt">) {
    const draftId = id ?? crypto.randomUUID();
    const { prepare, record } = packDraft({ ...draft, draftId, revision: revision + 1 });
    let stored = 0;
    await transact("readwrite", (store) => store.put(record(), draftId), async () => { await prepare(); stored = revision + 1; }, LOCAL_DRAFTS);
    return { id: draftId, revision: stored, forked: false, dropped: 0 };
  },
  remove(id: string) {
    return transact("readwrite", (store) => store.delete(id), undefined, LOCAL_DRAFTS).then(() => {}, () => {});
  },
};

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
