/**
 * Sharing into SocialHub (docs/specs/share-extension.md): what the installed web app receives
 * through its Web Share Target (the service worker keeps the POSTed form in the
 * `socialhub-share` cache and opens `/?share=<id>#chats`), classified into a link, text, photos,
 * videos, PDFs and other files; where it may go; and the chats the share sheet offers.
 * Apple counterpart: apple/SocialHubKit/Sources/SocialHubKit/ShareIntake.swift.
 */
import { matchesSearch } from "./search-text";
import { isDocumentFile } from "./chat-files";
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
/** Where the service worker keeps shared forms, sealed (static/reminder-sw.js). */
export const SHARE_DB = "socialhub-share-v2";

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
  if (share.files.length) {
    // Share hosts can repeat the attachment's source in several fields. Keep only the files.
    return { files: share.files };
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
export function allowsEvent(share: IncomingShare) {
  if (!share.url || share.files.length) return false;
  const path = new URL(share.url).pathname;
  const name = path.split("/").at(-1) ?? "";
  let decoded = name;
  try { decoded = decodeURIComponent(name); } catch { /* malformed escapes do not change the path */ }
  return fileKind("", decoded) === "file" && !isDocumentFile(decoded)
    && !/\.(svg|avif|ico|mp3|m4a|wav|flac|ogg|aac|zip|gz|7z)$/i.test(decoded);
}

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
  /** Chats already offered: they stay when it turns out that they still wait for this device. */
  offered?: ReadonlySet<string>;
}

/**
 * Every chat this browser can send to (not enrolling, pending, requests or archived) in one list,
 * most recent message first (pinning doesn't apply here); chats without messages come last.
 */
export function shareTargets(chats: Conversation[], options: TargetOptions = {}): ShareTarget[] {
  const keyed = chats.map((chat, index) => ({ chat, index, at: options.activity?.(chat) ?? -Infinity }));
  if (options.activity) keyed.sort((a, b) => b.at - a.at || a.index - b.index);
  return keyed.flatMap(({ chat }): ShareTarget[] => {
    if ((chat.enrolling && !options.offered?.has(chat.id)) || chat.group?.pending || chat.request || chat.archived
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

/** Reads and removes one shared form (sealed by the service worker in `socialhub-share-v2`);
 * undefined when missing, expired or unreadable. */
export async function takeCachedShare(id: string): Promise<IncomingShare | undefined> {
  if (!validId(id) || typeof indexedDB === "undefined" || !globalThis.crypto?.subtle) return undefined;
  // Builds before 19 Dec 2026 kept shares in clear Cache Storage: gone.
  if (typeof caches !== "undefined") void caches.delete(SHARE_CACHE).catch(() => {});
  const db = await new Promise<IDBDatabase | null>((resolve) => {
    const open = indexedDB.open(SHARE_DB, 1);
    open.onupgradeneeded = () => { open.result.createObjectStore("keys"); open.result.createObjectStore("items"); };
    open.onsuccess = () => resolve(open.result);
    open.onerror = () => resolve(null);
  });
  if (!db) return undefined;
  const tx = <T>(store: string, mode: IDBTransactionMode, run: (s: IDBObjectStore) => IDBRequest<T> | void) => new Promise<T | undefined>((resolve, reject) => {
    const t = db.transaction(store, mode);
    const request = run(t.objectStore(store));
    t.oncomplete = () => resolve(request ? request.result : undefined);
    t.onerror = t.onabort = () => reject(t.error);
  });
  try {
    type Row = { at: number; iv: Uint8Array<ArrayBuffer>; data: ArrayBuffer; typeIv: Uint8Array<ArrayBuffer>; type: ArrayBuffer };
    const row = await tx<Row>("items", "readonly", (s) => s.get(id));
    if (!row) return undefined;
    await tx("items", "readwrite", (s) => void s.delete(id));
    const key = await tx<CryptoKey>("keys", "readonly", (s) => s.get("share"));
    if (!key || Date.now() - row.at > 24 * 60 * 60 * 1000) return undefined;
    const aad = new TextEncoder().encode(`socialhub-share:${id}`);
    const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: row.iv, additionalData: aad }, key, row.data);
    const type = new TextDecoder().decode(await crypto.subtle.decrypt({ name: "AES-GCM", iv: row.typeIv, additionalData: aad }, key, row.type));
    const form = await new Response(plain, { headers: { "content-type": type } }).formData();
    const files = form.getAll("files").filter((entry): entry is File => entry instanceof File && entry.size > 0);
    const field = (name: string) => { const value = form.get(name); return typeof value === "string" ? value : undefined; };
    return parseIncomingShare({ title: field("title"), text: field("text"), url: field("url"), files });
  } catch {
    return undefined;
  } finally {
    db.close();
  }
}

/** Shares containing files omit host-supplied text and URLs. The user's own caption is kept. */
export function chatShareParts(share: Pick<IncomingShare, "title" | "text" | "url">, message: string, hasFiles: boolean) {
  if (hasFiles) return { text: message.trim(), link: undefined };
  if (!share.url) return { text: [message.trim(), share.text].filter(Boolean).join("\n"), link: undefined };
  // Hosts often repeat the link in the text: it goes once, as the card's message.
  const text = [message.trim(), share.text?.replace(share.url, "").trim()].filter(Boolean).join("\n");
  const title = share.title?.trim();
  return { text, link: { url: share.url, preview: title ? { title: [...title.replace(/\s+/gu, " ")].slice(0, 160).join("") } : undefined } };
}
