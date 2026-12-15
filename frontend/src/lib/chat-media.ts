/**
 * Photos and videos in chats (docs/specs/chat-media.md).
 *
 * Sending: the sender's device prepares each file with the post pipeline (`preparePostMedia`:
 * photos as a ≈480 px thumb, a 1280 px feed size and the full size up to 2560 px; videos
 * re-encoded to H.264 at most 1080p with a poster frame and the duration; EXIF and location
 * dropped by the re-encode) and a tiny blurred preview that travels inside the encrypted message,
 * so the bubble has its final shape at once. Accounts: the shared core encrypts every size as its
 * own media object with its own key, and the manifests go inside the MLS-encrypted message
 * (`backend().chats.sendMedia`). The demo keeps everything in this browser (`photo-store`).
 * Guests can't send files (the core and the server refuse it too).
 *
 * Receiving (docs/specs/media-sync.md): `chatMediaUrl` returns a cached object URL for one size.
 * Photos come from this browser's encrypted media store first (`media-store.ts`), else from the
 * core, and are then kept in the store; videos, voice messages and files stay in memory for the
 * session only. Items whose auto-download policy says "tap" (unknown senders, the settings) wait
 * for "Tap to download". When the server copy is gone (`410`), the browser asks the account's
 * native devices (`media_request`, "Requested · waiting for your other device") or, without one,
 * says "Open on your phone". The Apple app mirrors this in `ChatMedia.swift`.
 */
import { backend } from "./backend";
import { preparePostMedia, isPostVideo, type PreparedPostMedia } from "./demo-post-media";
import { MAX_POST_FILE_BYTES } from "./post-media-limits";
import { photoUrl, putPhoto } from "./photo-store";
import { changed } from "./store";
import type { ChatMedia, Conversation, Message } from "./types";
import { isSvgFile } from "./svg-attachments";
import { isPdf, type PreparedChatFile } from "./chat-files";
import { deleteSealedNotes, getMedia, putMedia, type StoredPart } from "./media-store";
import { mediaPolicy, mediaSync } from "./media-sync";
import { REAL_BACKEND } from "./backend/mode";
import { demoMediaFetch } from "./demo-media-sync";
import { t } from "./i18n";

/** Anything a chat message can carry: a photo or video with sizes, or a voice message or file. */
export type ChatItem = PreparedChatMedia | PreparedChatFile;
const isPlain = (item: ChatItem): item is PreparedChatFile => item.kind === "audio" || item.kind === "file";
/** Voice messages and files: one part (`full`), no thumbnails. */
export const isPlainMedia = (item?: ChatMedia) => item?.kind === "audio" || item?.kind === "file";
/** What the grid and the full-screen viewer show: photos, videos (and PDFs in the viewer). */
export const isVisual = (item?: ChatMedia) => item?.kind === "image" || item?.kind === "video";

/** Most photos and videos in one message (the core checks the same). */
export const MAX_CHAT_MEDIA = 10;
export type ChatMediaPart = "thumb" | "feed" | "poster" | "full";

export const isChatMediaFile = (file: File) =>
  isSvgFile(file) || /^image\/(jpeg|png|webp|gif|hei[cf])$/i.test(file.type) || /\.(jpe?g|png|webp|gif|hei[cf])$/i.test(file.name) || isPostVideo(file);

/** A prepared item: the post pipeline's sizes plus the blurred preview and the file name. */
export interface PreparedChatMedia extends PreparedPostMedia {
  blur: string;
  filename: string;
}

/** A ≈20 px JPEG of the thumb as a data URL: the bubble's blurred placeholder (≈1 KB). */
async function blurOf(thumbnail: Blob): Promise<string> {
  const bitmap = await createImageBitmap(thumbnail);
  try {
    const scale = 20 / Math.max(bitmap.width, bitmap.height);
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    canvas.getContext("2d")!.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    return canvas.toDataURL("image/jpeg", 0.6);
  } finally {
    bitmap.close();
  }
}

/** Prepare the chosen photos and videos on this device (in order). */
export async function prepareChatMedia(files: File[], onProgress?: (share: number) => void): Promise<PreparedChatMedia[]> {
  if (files.length > MAX_CHAT_MEDIA) throw new Error(t("chats.tooManyMedia", { max: MAX_CHAT_MEDIA }));
  const out: PreparedChatMedia[] = [];
  for (const [index, file] of files.entries()) {
    if (!isPostVideo(file) && file.size > MAX_POST_FILE_BYTES) throw new Error(t("chats.photoTooLarge"));
    const prepared = await preparePostMedia(file, {
      onProgress: (share) => onProgress?.((index + share) / files.length),
    });
    out.push({ ...prepared, blur: await blurOf(prepared.thumbnail), filename: cleanName(file.name, prepared) });
  }
  onProgress?.(1);
  return out;
}

/** The name a download gets: the chosen name with the extension of what was actually sent. */
function cleanName(name: string, prepared: PreparedPostMedia) {
  const base = name.replace(/\.[^.]+$/, "").replace(/[\\/:*?"<>|\u0000-\u001f]/g, "").trim().slice(0, 80) || (prepared.kind === "video" ? "video" : "photo");
  return `${base}.${extension(prepared.file.type, prepared.kind)}`;
}
function extension(type: string, kind: string) {
  if (/webp/.test(type)) return "webp";
  if (/png/.test(type)) return "png";
  if (/webm/.test(type)) return "webm";
  return kind === "video" ? "mp4" : "jpg";
}

/** What a message stores about its media before (or without) a server: shape and local URLs. */
export function localChatMedia(items: ChatItem[]): ChatMedia[] {
  return items.map((item) => isPlain(item) ? {
    kind: item.kind, width: 1, height: 1, duration: item.duration, waveform: item.waveform, filename: item.filename, mime: item.mime, size: item.size,
    ...(item.pausesRemoved ? { pausesRemoved: true } : {}),
    thumbnail: !!item.thumbnail, pages: item.pages, summary: item.summary,
    local: { full: URL.createObjectURL(item.file), thumb: item.thumbnail && URL.createObjectURL(item.thumbnail) },
  } : ({
    kind: item.kind, width: item.width, height: item.height, duration: item.duration, blur: item.blur, filename: item.filename,
    local: { thumb: URL.createObjectURL(item.thumbnail), feed: URL.createObjectURL(item.feed ?? item.thumbnail), full: URL.createObjectURL(item.file), poster: item.poster ? URL.createObjectURL(item.poster) : undefined },
  }));
}

/** The demo: keep the sizes in this browser so the chat survives a reload. */
export async function storeDemoChatMedia(items: ChatItem[]): Promise<ChatMedia[]> {
  return Promise.all(items.map(async (item) => isPlain(item) ? {
    kind: item.kind, width: 1, height: 1, duration: item.duration, waveform: item.waveform, filename: item.filename, mime: item.mime, size: item.size,
    ...(item.pausesRemoved ? { pausesRemoved: true } : {}),
    thumbnail: !!item.thumbnail, pages: item.pages,
    stored: { full: await putPhoto(item.file), thumb: item.thumbnail && await putPhoto(item.thumbnail) },
  } : ({
    kind: item.kind, width: item.width, height: item.height, duration: item.duration, blur: item.blur, filename: item.filename,
    stored: {
      thumb: await putPhoto(item.thumbnail), feed: await putPhoto(item.feed ?? item.thumbnail), full: await putPhoto(item.file),
      poster: item.poster ? await putPhoto(item.poster) : undefined,
    },
  })));
}

// ---- receiving: decrypted sizes as cached object URLs -------------------------------------------

/**
 * One size of an item: "ready" with a URL; "loading"; "tap" (waits for "Tap to download");
 * "requested" (the server copy is gone, the account's native devices were asked); "unavailable"
 * (gone, and no native app: "Open on your phone"); "expired" (view-once and timed media only);
 * "failed". `source` says where a ready photo came from ("store": this browser's media store).
 */
export type ChatMediaState = "loading" | "ready" | "expired" | "failed" | "tap" | "requested" | "unavailable";
type Entry = { url?: string; state: ChatMediaState; source?: "store" | "remote"; bytes?: number };
const cache = new Map<string, Entry>();
// Keep recent decrypted blobs for backscroll, while allowing a currently open large file to play.
function trimDecodedMedia(protectedKey: string) {
  let bytes = 0;
  let count = 0;
  for (const entry of cache.values()) {
    if (entry.bytes !== undefined) { bytes += entry.bytes; count++; }
  }
  const maxBytes = 64 * 1024 * 1024;
  if (bytes <= maxBytes && count <= 128) return;
  const displayed = new Set(Array.from(document.querySelectorAll<HTMLImageElement | HTMLMediaElement>("img[src], audio[src], video[src]"),
    element => element.currentSrc || element.src));
  for (const [key, entry] of cache) {
    if (bytes <= maxBytes && count <= 128) break;
    if (key === protectedKey || entry.bytes === undefined || !entry.url || displayed.has(entry.url)) continue;
    URL.revokeObjectURL(entry.url);
    cache.delete(key);
    bytes -= entry.bytes;
    count--;
  }
}
/** Photo sizes looked for in the media store and not found (they then follow the policy). */
const absent = new Set<string>();
const key = (chat: string, message: string, index: number, part: ChatMediaPart) => `${chat}/${message}/${index}/${part}`;
/**
 * Photo sizes the browser keeps: the previews in the chat (docs/specs/chat-history.md "Storage").
 * Full-size photos, videos, voice messages and files open transiently from the server or the
 * native app's storage; a browser can be cleared, so it never holds the only copy.
 */
const keptPart = (item: ChatMedia, part: ChatMediaPart): part is StoredPart => item.kind === "image" && (part === "thumb" || part === "feed");
const sentAt = (message: Message) => Date.parse(message.sentAt ?? "") || Date.now();

/** The server (accounts) or, in the demo, the stand-in for the media-sync fixtures. */
function remoteMedia() {
  const remote = backend().chats?.media;
  if (remote) return remote.bind(backend().chats);
  return REAL_BACKEND ? undefined : demoMediaFetch;
}

/** Where one size of a media item is: a local URL, a stored demo photo, the media store or the core. */
export function chatMediaUrl(chat: Conversation, message: Message, index: number, part: ChatMediaPart, cacheOnly = false): Entry {
  if (message.expiry && !message.upload && (message.expiry.status !== "opened" ||
      (message.expiry.ends_at != null && message.expiry.ends_at <= Date.now()))) return { state: "expired" };
  const item = message.media?.[index];
  if (!item || (isPlainMedia(item) && part !== "full" && !(item.thumbnail && part === "thumb"))) return { state: "failed" };
  const localPart = part === "poster" ? item.local?.poster ?? item.local?.feed : item.local?.[part];
  if (localPart) return { url: localPart, state: "ready" };
  if (item.stored) {
    const id = part === "poster" ? item.stored.poster ?? item.stored.feed : item.stored[part];
    const url = id ? photoUrl(id) : undefined;
    return url ? { url, state: "ready" } : { state: "loading" };
  }
  const k = key(chat.id, message.id, index, part);
  const known = cache.get(k);
  if (known) {
    if (known.bytes !== undefined) { cache.delete(k); cache.set(k, known); }
    return known;
  }
  const policy = mediaPolicy(chat, message, index, item.kind === "file" && part === "thumb");
  // Kept photos show whatever the policy: they were downloaded before.
  const kept = keptPart(item, part);
  if (policy !== "auto" && (!kept || absent.has(k))) return { state: policy === "tap" ? "tap" : "loading" };
  const remote = remoteMedia();
  if (!remote) return { state: "failed" };
  if (cacheOnly) return { state: "loading" };
  const entry: Entry = { state: "loading" };
  cache.set(k, entry);
  const settle = (next: Entry) => {
    if (cache.get(k) !== entry) { if (next.url) URL.revokeObjectURL(next.url); return; }
    cache.set(k, next);
    if (next.bytes !== undefined) trimDecodedMedia(k);
  };
  void (async () => {
    const stored = kept ? await getMedia(chat.id, message.id, index, part) : undefined;
    if (stored) return settle({ url: URL.createObjectURL(stored), bytes: stored.size, state: "ready", source: "store" });
    if (policy !== "auto") {
      // Not kept here and not to be fetched by itself: back to the policy's state.
      absent.add(k);
      cache.delete(k);
      return;
    }
    try {
      const blob = await remote(chat.id, message.id, index, part);
      settle({ url: URL.createObjectURL(blob), bytes: blob.size, state: "ready", source: "remote" });
      if (kept) void putMedia({ chat: chat.id, message: message.id, index, part, at: sentAt(message), filename: item.filename }, blob);
    } catch (error) {
      settle({ state: /^410\b|expired/.test((error as Error).message) ? await gone(chat.id, message.id, index) : "failed" });
    }
  })().finally(changed);
  return entry;
}

// ---- server copy gone: ask the account's native devices -------------------------------------

/** Items asked for in this page, `chat/message/index`. */
const requested = new Set<string>();
let batch: { chat: string; message: string; index: number }[] = [];
let flushing: Promise<void> | null = null;
/** One `media_request` for all items found gone in the same moment (e.g. a chat opening). */
function requestSoon(item: { chat: string; message: string; index: number }) {
  batch.push(item);
  flushing ??= Promise.resolve().then(async () => {
    const items = batch;
    batch = [];
    flushing = null;
    await backend().chats?.mediaSync?.request(items).catch(() => {});
  });
}
async function gone(chat: string, message: string, index: number): Promise<ChatMediaState> {
  if (!mediaSync.native) return "unavailable";
  const item = `${chat}/${message}/${index}`;
  const sync = backend().chats?.mediaSync;
  if (!requested.has(item)) {
    requested.add(item);
    if (sync && !(await sync.requested({ chat, message, index }).catch(() => false))) requestSoon({ chat, message, index });
  }
  return "requested";
}

/** On chat open and refresh: apply refills from the account's other devices and load them. */
export async function applyMediaRefills() {
  const sync = backend().chats?.mediaSync;
  if (!sync || !requested.size) return;
  const applied = await sync.refillsApply().catch(() => []);
  for (const { chat, message, index } of applied) {
    requested.delete(`${chat}/${message}/${index}`);
    for (const part of ["thumb", "feed", "poster", "full"] as const) cache.delete(key(chat, message, index, part));
  }
  if (applied.length) changed();
}
export const waitingForRefills = () => requested.size > 0;

/** Deleted from this browser's media store (Storage screen): show what the server still has. */
export function forgetStoredMedia(chat: string, message?: string) {
  const prefix = message ? `${chat}/${message}/` : `${chat}/`;
  for (const [k, entry] of cache) {
    if (!k.startsWith(prefix) || entry.source !== "store") continue;
    if (entry.url) URL.revokeObjectURL(entry.url);
    cache.delete(k);
  }
  changed();
}
export function forgetChatMedia(chat: string, message: string) {
  void deleteSealedNotes(chat, message);
  const prefix = `${chat}/${message}/`;
  for (const [key, entry] of cache) {
    if (!key.startsWith(prefix)) continue;
    if (entry.url) URL.revokeObjectURL(entry.url);
    cache.delete(key);
  }
  changed();
}

/**
 * Drops the decrypted copies of messages no longer in the chat (cleared for everyone on another
 * device, expired, deleted). No re-render: nothing shows them any more.
 */
export function pruneChatMedia(chat: Conversation) {
  const prefix = `${chat.id}/`;
  if (!cache.size) return;
  const kept = new Set(chat.messages.map(({ id }) => id));
  for (const [k, entry] of cache) {
    if (!k.startsWith(prefix) || kept.has(k.slice(prefix.length).split("/")[0])) continue;
    if (entry.url) URL.revokeObjectURL(entry.url);
    cache.delete(k);
  }
}

/** The sender's own message as the server knows it: keep showing the local copies. */
export function adoptLocalChatMedia(chatId: string, messageId: string, media: ChatMedia[]) {
  media.forEach((item, index) => {
    if (!item.local) return;
    for (const part of ["thumb", "feed", "full"] as const) {
      const url = item.local[part];
      if (url) cache.set(key(chatId, messageId, index, part), { url, state: "ready" });
    }
    const poster = item.local.poster ?? item.local.feed;
    if (poster) cache.set(key(chatId, messageId, index, "poster"), { url: poster, state: "ready" });
  });
}

/** Try a failed load again (the retry under a broken thumbnail). */
export function retryChatMedia(chat: Conversation, message: Message, index: number) {
  for (const part of ["thumb", "feed", "poster", "full"] as const) {
    const k = key(chat.id, message.id, index, part);
    if (cache.get(k)?.state === "failed") cache.delete(k);
  }
  changed();
}

/** The decrypted full file (download and share). */
export async function chatMediaBlob(chat: Conversation, message: Message, index: number): Promise<Blob> {
  const item = message.media?.[index];
  if (!item) throw new Error("media_not_found");
  // Saved bytes match the recipient's copy, including the core's final metadata removal.
  const remote = remoteMedia();
  if (remote && !message.upload && !item.local && !item.stored) {
    if (item.kind === "image") {
      const stored = await getMedia(chat.id, message.id, index, "full");
      if (stored) return stored;
    }
    try {
      return await remote(chat.id, message.id, index, "full");
    } catch (error) {
      // Gone from the server: ask the account's native devices (or say to open it on the phone).
      if (/^410\b|expired/.test((error as Error).message)) throw new Error(`410: ${await gone(chat.id, message.id, index)}`);
      throw error;
    }
  }
  const local = item.local?.full ?? (item.stored ? photoUrl(item.stored.full) : undefined);
  if (!local) throw new Error("media_not_found");
  return (await fetch(local)).blob();
}

/** A sensible file name: the sender's name for it, else "SocialHub photo 2026-11-29 14-05.jpg". */
export function chatMediaFilename(message: Message, index: number, type = "") {
  const item = message.media?.[index];
  if (item?.filename) return item.filename;
  const when = message.sentAt ? new Date(message.sentAt) : new Date();
  const pad = (n: number) => String(n).padStart(2, "0");
  const stamp = `${when.getFullYear()}-${pad(when.getMonth() + 1)}-${pad(when.getDate())} ${pad(when.getHours())}-${pad(when.getMinutes())}`;
  const kind = item?.kind === "video" ? "video" : "photo";
  return `SocialHub ${kind} ${stamp}.${extension(type, kind)}`; // i18n-ignore: a download file name
}

/** Save the decrypted file with its name (web: a download). */
export async function downloadChatMedia(chat: Conversation, message: Message, index: number) {
  if (message.expiry) throw new Error(t("chats.disappearingMediaNoSave"));
  const blob = await chatMediaBlob(chat, message, index);
  const href = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = href;
  link.download = chatMediaFilename(message, index, blob.type);
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(href), 1000);
}

/** Share the decrypted file through the system (Save to Photos/Files where offered). */
export async function shareChatMedia(chat: Conversation, message: Message, index: number) {
  if (message.expiry) throw new Error(t("chats.disappearingMediaNoSave"));
  const blob = await chatMediaBlob(chat, message, index);
  const file = new File([blob], chatMediaFilename(message, index, blob.type), { type: blob.type });
  await navigator.share({ files: [file] });
}
export const canShareFiles = () => {
  try {
    return typeof navigator !== "undefined" && !!navigator.canShare?.({ files: [new File([""], "x.jpg", { type: "image/jpeg" })] });
  } catch {
    return false;
  }
};

/** Every photo and video of a chat in order, for swiping through in the viewer. */
export function chatMediaList(chat: Conversation) {
  const out: { message: Message; index: number }[] = [];
  // Photos, videos and PDFs (the viewer shows a PDF too); voice messages and other files have
  // their own bubbles.
  for (const message of chat.messages) message.media?.forEach((item, index) => {
    if (isVisual(item) || (item.kind === "file" && (item.thumbnail || isPdf(item.filename, item.mime)))) out.push({ message, index });
  });
  return out;
}

/** "0:42" (videos in bubbles and the viewer). */
export function mediaClock(seconds = 0) {
  const total = Math.max(0, Math.round(seconds));
  return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, "0")}`;
}
