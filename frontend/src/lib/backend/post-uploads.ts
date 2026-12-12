/**
 * Background uploads of composer attachments through the core (real backend only).
 *
 * As soon as an attachment is prepared, its variants are handed to the core one file at a time:
 * `media_begin` (the full photo or the video), `media_preview` (thumb), `media_feed` (feed size),
 * `media_poster` (a video's full poster) and `media_keyframe` (video stills), then
 * `media_upload_part` until the encrypted object is complete. Each call resumes where the server
 * left off, so a failed upload continues from its last chunk when the post is sent.
 *
 * Metadata (docs/specs/posting.md "Media metadata"): the core removes every photo's and video's
 * metadata before encrypting. When a public draft's AI check says an item is AI-generated, the
 * item is uploaded once more with `ai: true`, so the core writes the AI marker (IPTC Digital
 * Source Type) into it and every variant; leaving the public audience uploads it again without.
 * AI media are rare, so this stays a plain second upload. Posting a public draft first waits for
 * every item's check, so the stored bytes always match the label.
 */
import type { PreparedPostMedia } from "../demo-post-media";
import type { PreparedChatFile } from "../chat-files";
/** A photo or video with its sizes, or a chat's voice message or file (one object, no sizes). */
import type { PreparedPostAudio } from "../post-audio";
type UploadItem = PreparedPostMedia | PreparedChatFile | PreparedPostAudio;
const plain = (item: UploadItem): item is PreparedChatFile | PreparedPostAudio => item.kind === "audio" || item.kind === "file";
import type { MediaAiCheck, MediaUploadState, MediaUploads, PublishProgress } from "./types";

type CoreCall = <T = unknown>(op: string, args?: object, bytes?: ArrayBuffer) => Promise<T>;

interface Entry {
  item: UploadItem;
  state: MediaUploadState;
  handle?: string;
  /** Variants already attached to `handle`. */
  attached: boolean;
  cancelled: boolean;
  run?: Promise<void>;
  /** Upload-time AI check (public drafts only); `aiRun` invalidates a check that was cleared. */
  ai?: MediaAiCheck;
  aiRun?: number;
  /** The running check (posting a public draft waits for it). */
  aiPending?: Promise<void>;
  /** The last verdict for this item; it outlives leaving the public audience (same picture). */
  verdict?: boolean;
  /** Whether `handle` was uploaded with the AI marker. */
  marked: boolean;
}

/** An upload-time AI check that takes longer shows nothing (posting checks again). */
const AI_CHECK_TIMEOUT_MS = 30_000;
/** Chunks sent per `media_upload_part` call (1 MiB each): small enough for smooth progress. */
const CHUNKS_PER_CALL = 2;
const CHUNK = 1024 * 1024;

/**
 * `chat`: upload as that chat's media (docs/specs/chat-media.md): members only, expiring with
 * chat media, and without the keyframes that only a public post's check needs.
 */
export function createMediaUploads(core: CoreCall, canUpload: () => boolean, chat?: string): MediaUploads & {
  /**
   * Wait for these items (starting or resuming them) and return their handles in order. A
   * `publicDraft` also waits for every item's AI check (and its upload with the marker).
   */
  ready(items: UploadItem[], progress?: (progress: PublishProgress) => void, publicDraft?: boolean): Promise<string[]>;
  /** `post` used these handles: forget them without deleting anything on the server. */
  consumed(ids: string[]): void;
  discard(id: string, localOnly?: boolean): void;
  handle(id: string): string | undefined;
  marked(id: string): boolean;
  adopt(item: UploadItem, handle: string, marked?: boolean): void;
  forget(id: string): void;
} {
  const entries = new Map<string, Entry>();
  const listeners = new Set<() => void>();
  let queue: Promise<void> = Promise.resolve();
  const emit = () => { for (const listener of listeners) listener(); };
  const estimate = (item: UploadItem) => Math.max(1, Math.ceil(item.file.size / CHUNK));
  const declaration = (entry: Entry) => "aiProvenance" in entry.item ? entry.item.aiProvenance : undefined;
  /** Existing export marker for a provider verdict. Original provenance travels in the manifest. */
  const wantsMarker = (entry: Entry) => !chat && !declaration(entry) && entry.ai?.phase === "done" && entry.ai.ai === true;
  /** Until `entry.run` stops changing (a marker change starts a new upload). */
  async function settled(entry: Entry) {
    for (;;) {
      const run = entry.run;
      await run;
      if (entry.run === run) return;
    }
  }
  /** Upload again when the marker the handle carries differs from what the verdict asks for. */
  function remark(entry: Entry) {
    if (entry.cancelled || entries.get(entry.item.id) !== entry || entry.state.phase !== "uploaded") return;
    if (entry.marked === wantsMarker(entry)) return;
    drop(entry);
    entry.attached = false;
    entry.state = { phase: "waiting", done: 0, total: estimate(entry.item) };
    enqueue(entry);
  }

  function drop(entry: Entry, localOnly = false) {
    const { handle } = entry;
    entry.handle = undefined;
    if (handle) void core(localOnly ? "media_forget" : "media_discard", { handle }).catch(() => {});
  }

  async function upload(entry: Entry) {
    if (entry.cancelled) return;
    const { item } = entry;
    entry.state = { ...entry.state, phase: "uploading", error: undefined };
    emit();
    try {
      if (!entry.handle) {
        // Voice messages and files: a `chat_file` object (any type, up to 100 MB), no sizes.
        const marked = wantsMarker(entry);
        const provenance = declaration(entry);
        const begun = await core<{ handle: string; chunks: number; reused?: boolean }>(
          !chat && item.kind === "audio" ? "post_audio_begin" : "media_begin",
          chat ? { chat, ...(plain(item) && "filename" in item ? { file: true, filename: item.filename, mime: item.mime } : {}) } : {
            ...(marked ? { ai: true } : {}), ...(provenance ? { ai_provenance: provenance } : {}),
          },
          await item.file.arrayBuffer());
        entry.handle = begun.handle;
        entry.marked = marked;
        entry.attached = false;
        entry.state = { phase: "uploading", done: 0, total: begun.chunks || estimate(item) };
        emit();
        // The same file is in one of this account's drafts already (docs/specs/posting.md
        // "Drafts"): its stored object and variants are used again, nothing is uploaded.
        if (begun.reused) {
          entry.attached = true;
          entry.state = { phase: "uploaded", done: entry.state.total, total: entry.state.total };
          emit();
          return;
        }
      }
      if (entry.cancelled) return drop(entry);
      if (!entry.attached && plain(item)) {
        if ("thumbnail" in item && item.thumbnail) await core("media_preview", { handle: entry.handle }, await item.thumbnail.arrayBuffer());
        entry.attached = true;
      }
      if (!entry.attached && !plain(item)) {
        const handle = entry.handle;
        await core("media_preview", { handle }, await item.thumbnail.arrayBuffer());
        if (item.feed) await core("media_feed", { handle }, await item.feed.arrayBuffer());
        if (item.poster) await core("media_poster", { handle }, await item.poster.arrayBuffer());
        if (item.document) await core("media_document", { handle, filename: item.document.filename, pages: item.document.pages }, await item.document.file.arrayBuffer());
        if (!chat) for (const frame of (item.keyframes ?? []).slice(0, 8)) await core("media_keyframe", { handle }, await frame.arrayBuffer());
        entry.attached = true;
      }
      let done = entry.state.done;
      for (;;) {
        if (entry.cancelled) return drop(entry);
        const part = await core<{ done: number; total: number; complete: boolean }>("media_upload_part",
          { handle: entry.handle, first: done, count: CHUNKS_PER_CALL });
        if (entry.cancelled) return drop(entry);
        done = part.done;
        entry.state = { phase: part.complete ? "uploaded" : "uploading", done: part.done, total: part.total };
        emit();
        if (part.complete) break;
      }
      // The verdict changed while this upload ran: upload it again with or without the marker.
      if (entry.marked !== wantsMarker(entry)) {
        drop(entry);
        entry.attached = false;
        entry.state = { phase: "uploading", done: 0, total: estimate(item) };
        return upload(entry);
      }
    } catch (error) {
      if (entry.cancelled) return drop(entry);
      const message = String((error as Error)?.message ?? error);
      // The core no longer knows the handle (restarted worker): start over with a new one.
      if (/unknown_media/.test(message)) entry.handle = undefined;
      entry.state = { ...entry.state, phase: "failed", error: message };
      emit();
    }
  }

  function enqueue(entry: Entry) {
    entry.state = { ...entry.state, phase: "waiting", error: undefined };
    const run = queue.then(() => upload(entry));
    entry.run = run;
    queue = run.catch(() => {});
    emit();
  }

  function add(item: UploadItem) {
    if (entries.has(item.id) || !canUpload()) return;
    const entry: Entry = { item, state: { phase: "waiting", done: 0, total: estimate(item) }, attached: false, cancelled: false, marked: false };
    entries.set(item.id, entry);
    enqueue(entry);
  }

  function discard(id: string, localOnly = false) {
    const entry = entries.get(id);
    if (!entry) return;
    entries.delete(id);
    entry.cancelled = true;
    // A running upload drops its handle at its next step; an idle one is dropped now.
    if (entry.state.phase !== "uploading") drop(entry, localOnly);
    emit();
  }

  function checkAi(id: string) {
    const entry = entries.get(id);
    if (chat || !entry || entry.item.kind === "audio" || entry.cancelled || entry.state.phase !== "uploaded" || !entry.handle) return;
    if (entry.ai?.phase === "checking" || entry.ai?.phase === "done") return;
    const run = (entry.aiRun ?? 0) + 1;
    entry.aiRun = run;
    // Back to Everyone after Met: the same picture keeps its verdict, nothing is asked again.
    const declared = declaration(entry) !== undefined;
    if (declared || entry.verdict !== undefined) {
      entry.ai = { phase: "done", ai: declared || entry.verdict === true };
      emit();
      remark(entry);
      return;
    }
    entry.ai = { phase: "checking" };
    emit();
    const timeout = new Promise<null>((resolve) => setTimeout(() => resolve(null), AI_CHECK_TIMEOUT_MS));
    const check = core<{ ai: boolean | null }>("media_ai_check", { handle: entry.handle }).catch(() => null);
    entry.aiPending = Promise.race([check, timeout]).then((result) => {
      // Removed, or the draft left the public audience meanwhile: the result is dropped.
      if (entry.cancelled || entry.aiRun !== run) return;
      if (typeof result?.ai === "boolean") {
        entry.verdict = result.ai;
        entry.ai = { phase: "done", ai: result.ai };
      } else entry.ai = { phase: "failed" };
      emit();
      remark(entry);
    });
  }

  function clearAi(id: string) {
    const entry = entries.get(id);
    if (!entry?.ai) return;
    entry.aiRun = (entry.aiRun ?? 0) + 1;
    entry.ai = undefined;
    emit();
    // Met and close-friends media carry no marker.
    remark(entry);
  }

  /** An item of an opened synced draft: already uploaded, its objects named by `handle`. */
  function adopt(item: UploadItem, handle: string, marked = false) {
    const prior = entries.get(item.id);
    if (prior?.handle === handle) return;
    const total = estimate(item);
    entries.set(item.id, { item, handle, attached: true, cancelled: false, marked, state: { phase: "uploaded", done: total, total } });
    emit();
  }

  return {
    add,
    adopt,
    handle: (id) => {
      const entry = entries.get(id);
      return entry?.state.phase === "uploaded" ? entry.handle : undefined;
    },
    marked: (id) => entries.get(id)?.marked ?? false,
    forget(id) {
      const entry = entries.get(id);
      if (!entry) return;
      entries.delete(id);
      entry.cancelled = true;
      drop(entry, true);
      emit();
    },
    checkAi,
    clearAi,
    ai: (id) => entries.get(id)?.ai,
    state: (id) => entries.get(id)?.state,
    subscribe(listener) {
      listeners.add(listener);
      return () => { listeners.delete(listener); };
    },
    discard,
    discardAll() { for (const id of [...entries.keys()]) discard(id); },
    consumed(ids) {
      for (const id of ids) entries.delete(id);
      emit();
    },
    async ready(items, progress, publicDraft = false) {
      const report = () => {
        if (!progress || !items.length) return;
        let done = 0, total = 0, file = items.length;
        items.forEach((item, index) => {
          const state = entries.get(item.id)?.state;
          const size = state?.total || estimate(item);
          total += size;
          done += state?.phase === "uploaded" ? size : Math.min(size, state?.done ?? 0);
          if (state?.phase !== "uploaded" && file === items.length) file = index;
        });
        progress({ stage: "uploading", done, total, file: Math.min(file + 1, items.length), files: items.length });
      };
      const stop = progress ? (() => { listeners.add(report); return () => listeners.delete(report); })() : () => {};
      try {
        for (const item of items) {
          let entry = entries.get(item.id);
          if (!entry) {
            entry = { item, state: { phase: "waiting", done: 0, total: estimate(item) }, attached: false, cancelled: false, marked: false };
            entries.set(item.id, entry);
            enqueue(entry);
          } else if (entry.state.phase === "failed") enqueue(entry);
        }
        report();
        if (publicDraft && !chat) {
          // Every item's AI verdict before posting, so AI media carry the marker when stored.
          for (const item of items) {
            const entry = entries.get(item.id);
            if (!entry) continue;
            await settled(entry);
            if (entry.ai?.phase !== "done") {
              if (entry.ai?.phase === "failed") entry.ai = undefined;
              checkAi(item.id);
            }
          }
          await Promise.all(items.map((item) => entries.get(item.id)?.aiPending));
        }
        const handles: string[] = [];
        for (const item of items) {
          const entry = entries.get(item.id);
          if (!entry) throw new Error("upload_discarded");
          await settled(entry);
          if (entry.state.phase !== "uploaded" || !entry.handle) throw new Error(entry.state.error || "upload_failed");
          handles.push(entry.handle);
        }
        report();
        return handles;
      } finally {
        stop();
      }
    },
  };
}
