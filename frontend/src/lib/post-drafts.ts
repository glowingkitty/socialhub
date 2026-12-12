/**
 * Several unfinished posts (docs/specs/posting.md "Drafts").
 *
 * An account's drafts are end-to-end encrypted owner records synced between its devices by the
 * core (`backend/post-drafts-real.ts`); the demo and guests keep theirs in this browser
 * (`localPostDrafts`). Both store the same shape: the draft's text and audience, everything the
 * composer shows as one opaque `ui` JSON string, and per media item its own `ui` string. Synced
 * items carry a `handle` the core resolves to the encrypted media it stores (never a key).
 */
import type { DraftContent, DraftSummary, PostDrafts } from "./backend/types";
import type { PreparedPostMedia } from "./demo-post-media";
import type { PreparedPostAudio } from "./post-audio";
import { localDrafts } from "./post-draft-store";

/** What a media item's `ui` string holds: display metadata and the types of its files. */
export interface DraftMediaUi {
  id: string;
  kind: "image" | "video";
  width: number;
  height: number;
  duration?: number;
  drawing?: PreparedPostMedia["drawing"];
  fromCamera?: boolean;
  aiProvenance?: PreparedPostMedia["aiProvenance"];
  /** Uploaded with the AI marker. */
  marked?: boolean;
  types: { file: string; thumbnail: string; feed?: string; poster?: string };
  document?: { filename: string; pages?: number; type: string };
}
export interface DraftAudioUi {
  id: string;
  duration: number;
  transcript: PreparedPostAudio["transcript"];
}
/** What the draft's own `ui` string holds. */
export type DraftUi = Pick<DraftContent, "location" | "place" | "poll" | "includeAudio" | "flagged">;

export function mediaUi(item: PreparedPostMedia, marked = false): DraftMediaUi {
  return {
    id: item.id, kind: item.kind, width: item.width, height: item.height, duration: item.duration,
    drawing: item.drawing, fromCamera: item.fromCamera, aiProvenance: item.aiProvenance, marked: marked || undefined,
    types: { file: item.file.type, thumbnail: item.thumbnail.type, feed: item.feed?.type, poster: item.poster?.type },
    document: item.document && { filename: item.document.filename, pages: item.document.pages, type: item.document.file.type },
  };
}
export const draftUi = (draft: DraftContent): DraftUi =>
  ({ location: draft.location, place: draft.place, poll: draft.poll, includeAudio: draft.includeAudio, flagged: draft.flagged });

/** The first line of a draft, for the list (a poll's first question when there is no text). */
export function draftExcerpt(summary: DraftSummary, poll?: string) {
  const line = summary.text.split("\n").find((part) => part.trim())?.trim();
  return line || poll || "";
}

/** The demo's and a guest's drafts: in this browser only. */
export const localPostDrafts: PostDrafts = {
  synced: false,
  async list() {
    return (await localDrafts.list()).map((draft) => ({
      id: draft.draftId, revision: draft.revision ?? 1, text: draft.text, audience: draft.audience,
      media: draft.media.length, audio: !!draft.audio, poll: !!draft.poll, updatedAt: Date.parse(draft.savedAt) || 0,
    }));
  },
  async open(id) {
    const draft = (await localDrafts.list()).find((entry) => entry.draftId === id);
    if (!draft) throw new Error("draft_not_found");
    const { draftId: _id, revision, savedAt: _saved, ...content } = draft;
    return { id, revision: revision ?? 1, draft: content, marked: {} };
  },
  save: (id, revision, draft) => localDrafts.save(id, revision, draft),
  remove: (id) => localDrafts.remove(id),
};
