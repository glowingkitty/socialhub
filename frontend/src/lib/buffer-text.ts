/**
 * The text Buffer gets for a post, shown in the composer's "Also posting via Buffer" panel.
 * The rule (a place's closing "📍 at …" line, links only for public items, mentions) lives in the
 * shared core's `crosspost::buffer_text`, so web and Apple send the same text. Until the web
 * build exposes it, the panel shows the post's own text, which is what Buffer gets today.
 */
import type { MessageMention } from "./types";
import type { PostPlaceRef } from "./place-choices";

export interface BufferText { text: string; notes: string[] }
type CoreBufferText = (text: string, mentions: MessageMention[], place: PostPlaceRef | null) => BufferText;

let core: CoreBufferText | undefined;
/** The web core registers `buffer_text` here once it is loaded. */
export function setCoreBufferText(fn: CoreBufferText | undefined) { core = fn; }

export function bufferPreviewText(text: string, mentions: MessageMention[] = [], place: PostPlaceRef | null = null): BufferText {
  return core ? core(text, mentions, place) : { text, notes: [] };
}
