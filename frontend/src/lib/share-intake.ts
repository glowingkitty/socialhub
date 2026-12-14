/**
 * Sharing into SocialHub (docs/specs/share-extension.md): what the installed web app receives
 * through its Web Share Target (the service worker keeps the POSTed form in the
 * `socialhub-share` cache and opens `/?share=<id>#chats`), classified into a link, text, photos,
 * videos, PDFs and other files; where it may go; and the chats the share sheet offers.
 * Apple counterpart: apple/SocialHubKit/Sources/SocialHubKit/ShareIntake.swift.
 */
import { matchesSearch } from "./search-text";
import type { PreparedChatFile } from "./chat-files";
import type { Conversation, LinkPreview } from "./types";

export type SharedItemKind = "link" | "text" | "image" | "video" | "pdf" | "file";

export interface IncomingShareFile {
  name: string;
  kind: SharedItemKind;
  mimeType: string;
  file: File;
}

export interface IncomingShare {
  title?: string;
  text?: string;
  url?: string;
  files: IncomingShareFile[];
}

/** At most this many files per share (the Apple share sheet says the same). */
export const MAX_SHARE_FILES = 10;
export const SHARE_CACHE = "socialhub-share";
/** The cache key of one share (`/share-target/<id>`, written by static/reminder-sw.js). */
export const shareCacheKey = (id: string) => `/share-target/${id}`;

const IMAGE_EXT = new Set(["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tif", "tiff", "bmp"]);
const VIDEO_EXT = new Set(["mov", "mp4", "m4v", "avi", "3gp", "webm"]);

/** The kind of a file from its MIME type, else its extension. */
export function fileKind(type: string, name: string): SharedItemKind {
  const mime = type.toLowerCase();
  if (mime === "application/pdf") return "pdf";
  if (mime.startsWith("image/")) return "image";
  if (mime.startsWith("video/")) return "video";
  const ext = name.includes(".") ? name.split(".").pop()!.toLowerCase() : "";
  if (ext === "pdf") return "pdf";
  if (IMAGE_EXT.has(ext)) return "image";
  if (VIDEO_EXT.has(ext)) return "video";
  return "file";
}

/** The URL if it is an http(s) link with a host. */
export function webLink(text: string): string | undefined {
  try {
    const url = new URL(text);
    return (url.protocol === "https:" || url.protocol === "http:") && url.hostname ? url.href : undefined;
  } catch {
    return undefined;
  }
}

/** The text is exactly one web link (spaces around allowed). */
export function singleLink(text: string): string | undefined {
  const trimmed = text.trim();
  return /\s/.test(trimmed) ? undefined : webLink(trimmed);
}

/** The first http(s) link inside a text. */
export function firstLink(text: string): string | undefined {
  for (const match of text.matchAll(/https?:\/\/[^\s<>"]+/gi)) {
    const link = webLink(match[0].replace(/[.,;:!?)\]]+$/, ""));
    if (link) return link;
  }
  return undefined;
}

/**
 * Builds the share from the share target's fields. The first web link wins; a text that is only
 * a link becomes the link; later links stay in the text; a title equal to the text is dropped.
 */
export function parseIncomingShare({ title, text, url, files = [] }: { title?: string | null; text?: string | null; url?: string | null; files?: File[] }): IncomingShare {
  const share: IncomingShare = { files: [] };
  const texts: string[] = [];
  const addUrl = (raw: string) => {
    const link = webLink(raw.trim());
    if (!share.url && link) share.url = link;
    else if (raw.trim()) texts.push(raw.trim());
  };
  if (url?.trim()) addUrl(url);
  const body = text?.trim();
  if (body) {
    const only = singleLink(body);
    if (only) {
      if (!share.url) share.url = only;
      else if (only !== share.url) texts.push(body);
    } else texts.push(body);
  }
  for (const file of files.slice(0, MAX_SHARE_FILES)) {
    const name = file.name || "file";
    const kind = fileKind(file.type, name);
    share.files.push({ name, kind, mimeType: file.type || "application/octet-stream", file });
  }
  if (!share.url && texts[0]) share.url = firstLink(texts[0]);
  const kept = texts.filter((entry) => entry !== share.url);
  if (kept.length) share.text = kept.join("\n");
  // A host that passes the text itself as the title (Notes): keep it once, as the text.
  const cleanTitle = title?.trim();
  if (cleanTitle && !kept.includes(cleanTitle)) share.title = cleanTitle;
  return share;
}

export const isEmptyShare = (share: IncomingShare) => !share.url && !share.text && !share.files.length;

/** The kinds in display order: link, text, then each file's kind once. */
export function shareKinds(share: IncomingShare): SharedItemKind[] {
  const kinds: SharedItemKind[] = [];
  if (share.url) kinds.push("link");
  if (share.text) kinds.push("text");
  for (const file of share.files) if (!kinds.includes(file.kind)) kinds.push(file.kind);
  return kinds;
}

export const shareItemCount = (share: IncomingShare) => (share.url ? 1 : 0) + (share.text ? 1 : 0) + share.files.length;

/** Events are made from links only. */
export const allowsEvent = (share: IncomingShare) => !!share.url;

/** The text a new post or chat message starts with: the text, then the link (once). */
export function composedText(share: IncomingShare) {
  const parts: string[] = [];
  if (share.text?.trim()) parts.push(share.text.trim());
  if (share.url && !parts.some((part) => part.includes(share.url!))) parts.push(share.url);
  return parts.join("\n");
}

/** Known event platforms: a shared link to one of them offers "New event" first. */
export function isEventPage(link: string | undefined) {
  if (!link) return false;
  let url: URL;
  try { url = new URL(link); } catch { return false; }
  const bare = url.hostname.toLowerCase().replace(/^www\./, "");
  const path = url.pathname.toLowerCase();
  switch (bare) {
    case "lu.ma": case "luma.com": return path.length > 1;
    case "meetup.com": return path.includes("/events/");
    case "ra.co": case "residentadvisor.net": return path.startsWith("/events/");
    default: return bare.split(".")[0] === "eventbrite" && path.startsWith("/e/");
  }
}

// Chats in the share sheet

export interface ShareTarget {
  id: string;
  title: string;
  kind: "direct" | "group" | "channel";
  /** Community name for a channel. */
  subtitle?: string;
  personId?: string;
  /** A group's picture (its photo, else its generated avatar). People use their profile picture. */
  avatar?: string;
}

interface TargetOptions {
  /** The chat's last message time (ms), for "most recent first"; undefined: no messages yet. */
  activity?: (chat: Conversation) => number | undefined;
  groupPicture?: (chat: Conversation) => string;
}

/**
 * Every chat this browser can send to (not enrolling, pending, requests or archived) in one list,
 * most recent message first (pinning doesn't apply here); chats without messages come last.
 */
export function shareTargets(chats: Conversation[], options: TargetOptions = {}): ShareTarget[] {
  const keyed = chats.map((chat, index) => ({ chat, index, at: options.activity?.(chat) ?? -Infinity }));
  if (options.activity) keyed.sort((a, b) => b.at - a.at || a.index - b.index);
  return keyed.flatMap(({ chat }): ShareTarget[] => {
    if (chat.enrolling || chat.group?.pending || chat.request || chat.archived
      || (!chat.personIds.length && !chat.community)) return [];
    const kind = chat.community ? "channel" : chat.group || chat.personIds.length > 1 ? "group" : "direct";
    return [{
      id: chat.id, title: chat.title, kind,
      ...(chat.community ? { subtitle: chat.community.title } : {}),
      ...(kind === "direct" ? { personId: chat.personIds[0] } : {}),
      ...(kind === "group" && options.groupPicture ? { avatar: options.groupPicture(chat) } : {}),
    }];
  });
}

/** The sheet's one list: every chat in order, or the ones matching the search. */
export function shareList(targets: ShareTarget[], query = ""): ShareTarget[] {
  return query.trim() ? targets.filter((target) => matchesSearch(query, target.title, target.subtitle)) : targets;
}

// The share target's cache (static/reminder-sw.js)

const validId = (id: string) => /^[a-zA-Z0-9-]{8,64}$/.test(id);

/** Reads and removes one shared form; undefined when missing or expired. */
export async function takeCachedShare(id: string): Promise<IncomingShare | undefined> {
  if (!validId(id) || typeof caches === "undefined") return undefined;
  const cache = await caches.open(SHARE_CACHE);
  const response = await cache.match(shareCacheKey(id));
  if (!response) return undefined;
  await cache.delete(shareCacheKey(id));
  const form = await response.formData();
  const files = form.getAll("files").filter((entry): entry is File => entry instanceof File && entry.size > 0);
  const field = (name: string) => { const value = form.get(name); return typeof value === "string" ? value : undefined; };
  return parseIncomingShare({ title: field("title"), text: field("text"), url: field("url"), files });
}

// Hand-over to the chat screen: it sends through its own pipeline (the same as its composer).

/** A link shared on its own goes as its own message with its card (title from the sharing app). */
export interface SharedLink { url: string; preview?: LinkPreview }

export interface ChatShare {
  chatId: string;
  /** The person's message and the shared text (and the link when files go along), sent first. */
  text: string;
  files: File[];
  link?: SharedLink;
  /** A voice message recorded in the share sheet. */
  voice?: PreparedChatFile;
}

let pendingChatShare: ChatShare | undefined;

export function queueChatShare(share: ChatShare) {
  pendingChatShare = share;
}

/** The chat screen takes the share queued for this chat (once). */
export function takeChatShare(chatId: string) {
  if (pendingChatShare?.chatId !== chatId) return undefined;
  const share = pendingChatShare;
  pendingChatShare = undefined;
  return share;
}

/**
 * What a share sends to a chat, in order: the person's message, the shared text, the link as its
 * own message (so its card can show, built on this device from what the sharing app gave), then
 * the files; with files the link goes in their caption instead.
 */
export function chatShareParts(share: Pick<IncomingShare, "title" | "text" | "url">, message: string, hasFiles: boolean) {
  if (!share.url || hasFiles) return { text: [message.trim(), composedText(share as IncomingShare)].filter(Boolean).join("\n"), link: undefined };
  // Hosts often repeat the link in the text: it goes once, as the card's message.
  const text = [message.trim(), share.text?.replace(share.url, "").trim()].filter(Boolean).join("\n");
  const title = share.title?.trim();
  return { text, link: { url: share.url, preview: title ? { title: [...title.replace(/\s+/gu, " ")].slice(0, 160).join("") } : undefined } };
}
