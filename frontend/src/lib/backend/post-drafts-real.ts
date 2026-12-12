/**
 * An account's drafts through the core (docs/specs/posting.md "Drafts"): each draft is an
 * end-to-end encrypted owner record synced between the account's devices. The core keeps every
 * media key; this side sends and receives handles of uploaded media and the composer's display
 * fields as opaque JSON strings (`../post-drafts.ts`).
 */
import type { PreparedPostMedia } from "../demo-post-media";
import type { PreparedPostAudio } from "../post-audio";
import { draftUi, mediaUi, type DraftAudioUi, type DraftMediaUi, type DraftUi } from "../post-drafts";
import type { DraftContent, MediaUploads, PostDrafts } from "./types";

type CoreCall = <T = unknown>(op: string, args?: object, bytes?: ArrayBuffer) => Promise<T>;
type Uploads = Required<Pick<MediaUploads, "handle" | "marked" | "adopt">>;

interface CoreDraft {
  text: string;
  audience: DraftContent["audience"];
  ui?: string;
  updated_at?: number;
  media?: { ui?: string; handle?: string }[];
  audio?: { ui?: string; handle?: string } | null;
}
interface CoreEntry { id: string; revision: number; draft: CoreDraft }

const parse = <T,>(text: string | undefined, fallback: T): T => {
  try {
    return text ? JSON.parse(text) as T : fallback;
  } catch {
    return fallback;
  }
};

export function createSyncedDrafts(core: CoreCall, uploads: Uploads): PostDrafts {
  /** One part of an opened item, decrypted by the core. */
  const part = async (handle: string, name: string, type: string) =>
    new Blob([await core<ArrayBuffer>("draft_media", { handle, part: name })], { type });

  return {
    synced: true,
    async list() {
      const entries = await core<CoreEntry[]>("post_drafts");
      return entries.map(({ id, revision, draft }) => ({
        id, revision, text: draft.text, audience: draft.audience,
        media: draft.media?.length ?? 0, audio: !!draft.audio, poll: !!parse<DraftUi>(draft.ui, {}).poll,
        updatedAt: draft.updated_at ?? 0,
      }));
    },
    async open(id) {
      const entry = await core<CoreEntry>("post_draft_open", { id });
      const ui = parse<DraftUi>(entry.draft.ui, {});
      const marked: Record<string, boolean> = {};
      const media: PreparedPostMedia[] = [];
      for (const stored of entry.draft.media ?? []) {
        const meta = parse<DraftMediaUi | null>(stored.ui, null);
        if (!meta || !stored.handle) continue;
        const handle = stored.handle;
        const file = await part(handle, "file", meta.types.file);
        const item: PreparedPostMedia = {
          id: meta.id, kind: meta.kind, width: meta.width, height: meta.height, duration: meta.duration,
          drawing: meta.drawing, fromCamera: meta.fromCamera, aiProvenance: meta.aiProvenance,
          file,
          thumbnail: await part(handle, "preview", meta.types.thumbnail).catch(() => file),
          feed: meta.types.feed ? await part(handle, "feed", meta.types.feed).catch(() => undefined) : undefined,
          poster: meta.types.poster ? await part(handle, "poster", meta.types.poster).catch(() => undefined) : undefined,
          document: meta.document && { filename: meta.document.filename, pages: meta.document.pages, file: await part(handle, "document", meta.document.type) },
        };
        marked[item.id] = !!meta.marked;
        uploads.adopt(item, handle, !!meta.marked);
        media.push(item);
      }
      let audio: PreparedPostAudio | undefined;
      const storedAudio = entry.draft.audio;
      const audioUi = parse<DraftAudioUi | null>(storedAudio?.ui, null);
      if (storedAudio?.handle && audioUi) {
        audio = { id: audioUi.id, kind: "audio", duration: audioUi.duration, transcript: audioUi.transcript,
          file: await part(storedAudio.handle, "file", "audio/wav") };
        uploads.adopt(audio, storedAudio.handle);
      }
      return {
        id: entry.id, revision: entry.revision, marked,
        draft: { text: entry.draft.text, audience: entry.draft.audience, ...ui, media, audio },
      };
    },
    async save(id, revision, draft) {
      // Only finished uploads: an item still uploading joins the draft on the next save.
      const media = draft.media.flatMap((item) => {
        const handle = uploads.handle(item.id);
        return handle ? [{ handle, ui: JSON.stringify(mediaUi(item, uploads.marked(item.id))) }] : [];
      });
      const audioHandle = draft.audio && uploads.handle(draft.audio.id);
      const audio = draft.audio && audioHandle ? {
        handle: audioHandle,
        ui: JSON.stringify({ id: draft.audio.id, duration: draft.audio.duration, transcript: draft.audio.transcript } satisfies DraftAudioUi),
      } : undefined;
      const body = { text: draft.text, audience: draft.audience, ui: JSON.stringify(draftUi(draft)), media, ...(audio ? { audio } : {}) };
      const saved = await core<{ id: string; revision: number; forked: boolean; dropped: number; dropped_handles?: string[] }>(
        "post_draft_save", { id, revision, draft: body });
      const gone = new Set(saved.dropped_handles ?? []);
      const items = draft.audio ? [...draft.media, draft.audio] : draft.media;
      const droppedIds = items.filter((item) => gone.has(uploads.handle(item.id) ?? "")).map((item) => item.id);
      return { id: saved.id, revision: saved.revision, forked: saved.forked, dropped: saved.dropped, droppedIds };
    },
    async remove(id) {
      await core("post_draft_delete", { id });
    },
  };
}
