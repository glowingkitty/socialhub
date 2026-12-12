/**
 * Shared items in chats (docs/specs/chat-shared-items.md): the pure parts (wire form, the link
 * fallback, "Show more"), without app state, so unit specs and the Watch rules can share them.
 */
import { shortPostId } from "./post-share-route";
import type { SharedItem } from "./types";

export const MAX_EXCERPT = 280;
const ID = /^[A-Za-z0-9:_.-]{1,128}$/;

/** The reference a share sends for an event, space or project. */
export function gatheringSnapshot(kind: "event" | "space" | "project", id: string, name?: string, startsAt?: string, area?: string): SharedItem {
  return { kind, id, ...(name ? { name } : {}), ...(startsAt && kind !== "space" ? { startsAt } : {}), ...(area ? { area } : {}) };
}

/** The wire form inside the encrypted body (the core cleans it again on both ends). */
export function wireShared(item: SharedItem): Record<string, unknown> {
  if (item.kind === "post") {
    return { kind: "post", id: item.id, audience: item.audience, author: item.author, author_id: item.authorId,
      created_at: item.createdAt, text: item.text, location: item.location, media_count: item.mediaCount,
      media_kind: item.mediaKind, ai: item.ai || undefined };
  }
  return { kind: item.kind, id: item.id, name: item.name, starts_at: item.startsAt, area: item.area };
}

type Wire = Record<string, unknown> | null | undefined;
const str = (value: unknown) => typeof value === "string" && value ? value : undefined;

/** A core history row's `shared` → the app's reference; anything malformed is dropped. */
export function sharedFromWire(value: Wire): SharedItem | undefined {
  if (!value || typeof value !== "object") return undefined;
  const id = str(value.id);
  if (!id || !ID.test(id)) return undefined;
  if (value.kind === "post") {
    const audience = value.audience;
    if (audience !== "public" && audience !== "met" && audience !== "close") return undefined;
    const open = audience === "public";
    const count = typeof value.media_count === "number" ? Math.min(50, Math.max(0, Math.floor(value.media_count))) : 0;
    return {
      kind: "post", id, audience,
      ...(str(value.author) ? { author: str(value.author) } : {}),
      ...(str(value.author_id) ? { authorId: str(value.author_id) } : {}),
      ...(str(value.created_at) ? { createdAt: str(value.created_at) } : {}),
      ...(open && str(value.text) ? { text: str(value.text)!.slice(0, MAX_EXCERPT * 2) } : {}),
      ...(open && str(value.location) ? { location: str(value.location) } : {}),
      ...(open && count ? { mediaCount: count, mediaKind: value.media_kind === "video" ? "video" : "image" } : {}),
      ...(open && value.ai === true ? { ai: true } : {}),
    };
  }
  if (value.kind === "event" || value.kind === "space" || value.kind === "project") {
    return gatheringSnapshot(value.kind, id, str(value.name), str(value.starts_at), str(value.area));
  }
  return undefined;
}

/**
 * A message that is only a link of this app to a post (`/p/<id>`) or to an event, space or
 * project (`/?panel=event:<id>`): older shares, sent before references existed.
 */
export function sharedFromLink(text: string, origin = location.origin): SharedItem | undefined {
  const clean = text.trim();
  if (!clean || /\s/.test(clean)) return undefined;
  let url: URL;
  try {
    url = new URL(clean);
  } catch {
    return undefined;
  }
  if (url.origin !== origin || url.username || url.password) return undefined;
  const post = !url.hash && !url.search ? shortPostId(url.pathname) : null;
  if (post) return ID.test(post) ? { kind: "post", id: post, audience: "public" } : undefined;
  const panel = /^(event|project|space):(.+)$/.exec(url.searchParams.get("panel") ?? "");
  if (url.pathname !== "/" || !panel || !ID.test(panel[2])) return undefined;
  if (url.hash && url.hash !== `#${panel[1]}s`) return undefined;
  return { kind: panel[1] as "event" | "space" | "project", id: panel[2] };
}

/** Whether a reference came with a snapshot (a link alone doesn't). */
export function hasSnapshot(item: SharedItem) {
  return item.kind === "post" ? !!(item.author || item.createdAt) : !!item.name;
}

/** Text longer than this (or with more line breaks) gets "Show more". */
export function needsShowMore(text: string, lines = 4, perLine = 42) {
  const rows = text.split("\n").reduce((sum, line) => sum + Math.max(1, Math.ceil([...line].length / perLine)), 0);
  return rows > lines;
}
