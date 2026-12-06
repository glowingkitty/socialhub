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
 * Receiving: `chatMediaUrl` returns a cached object URL for one size, loading and decrypting it
 * on first use; expired chat media (`410`, CHAT_RETENTION_DAYS on the server) is reported so
 * the bubble can say so. The Apple app mirrors this in `ChatMedia.swift`.
 */
import { backend } from "./backend";
import { preparePostMedia, isPostVideo, type PreparedPostMedia } from "./demo-post-media";
import { MAX_POST_FILE_BYTES } from "./post-media-limits";
import { photoUrl, putPhoto } from "./photo-store";
import { changed } from "./store";
import type { ChatMedia, Conversation, Message } from "./types";
import { isPdf, type PreparedChatFile } from "./chat-files";

/** Anything a chat message can carry: a photo or video with sizes, or a voice message or file. */
export type ChatItem = PreparedChatMedia | PreparedChatFile;
const isPlain = (item: ChatItem): item is PreparedChatFile => item.kind === "audio" || item.kind === "file";
/** Voice messages and files: one part (`full`), no thumbnails. */
export const isPlainMedia = (item?: ChatMedia) => item?.kind === "audio" || item?.kind === "file";
/** What the grid and the full-screen viewer show: photos, videos (and PDFs in the viewer). */
export const isVisual = (item?: ChatMedia) => item?.kind === "image" || item?.kind === "video";

/** Most photos and videos in one message (the core checks the same). */
export const MAX_CHAT_MEDIA = 10;
/** How long the server keeps chat photos and videos (server `CHAT_RETENTION_DAYS`). */
export const CHAT_MEDIA_DAYS = 7;
export type ChatMediaPart = "thumb" | "feed" | "poster" | "full";

export const isChatMediaFile = (file: File) =>
  /^image\/(jpeg|png|webp|gif|hei[cf])$/i.test(file.type) || /\.(jpe?g|png|webp|gif|hei[cf])$/i.test(file.name) || isPostVideo(file);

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
  if (files.length > MAX_CHAT_MEDIA) throw new Error(`You can send up to ${MAX_CHAT_MEDIA} photos and videos at once.`);
  const out: PreparedChatMedia[] = [];
  for (const [index, file] of files.entries()) {
    if (!isPostVideo(file) && file.size > MAX_POST_FILE_BYTES) throw new Error("Each photo can be up to 40 MB.");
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
    local: { full: URL.createObjectURL(item.file) },
  } : ({
    kind: item.kind, width: item.width, height: item.height, duration: item.duration, blur: item.blur, filename: item.filename,
    local: { thumb: URL.createObjectURL(item.thumbnail), feed: URL.createObjectURL(item.feed ?? item.thumbnail), full: URL.createObjectURL(item.file), poster: item.poster ? URL.createObjectURL(item.poster) : undefined },
  }));
}

/** The demo: keep the sizes in this browser so the chat survives a reload. */
export async function storeDemoChatMedia(items: ChatItem[]): Promise<ChatMedia[]> {
  return Promise.all(items.map(async (item) => isPlain(item) ? {
    kind: item.kind, width: 1, height: 1, duration: item.duration, waveform: item.waveform, filename: item.filename, mime: item.mime, size: item.size,
    stored: { full: await putPhoto(item.file) },
  } : ({
    kind: item.kind, width: item.width, height: item.height, duration: item.duration, blur: item.blur, filename: item.filename,
    stored: {
      thumb: await putPhoto(item.thumbnail), feed: await putPhoto(item.feed ?? item.thumbnail), full: await putPhoto(item.file),
      poster: item.poster ? await putPhoto(item.poster) : undefined,
    },
  })));
}

// ---- receiving: decrypted sizes as cached object URLs -------------------------------------------

type Entry = { url?: string; state: "loading" | "ready" | "expired" | "failed" };
const cache = new Map<string, Entry>();
const key = (chat: string, message: string, index: number, part: ChatMediaPart) => `${chat}/${message}/${index}/${part}`;

/** Where one size of a media item is: a local URL, a stored demo photo, or the core. */
export function chatMediaUrl(chat: Conversation, message: Message, index: number, part: ChatMediaPart, cacheOnly = false): Entry {
  if (message.expiry && !message.upload && (message.expiry.status !== "opened" ||
      (message.expiry.ends_at != null && message.expiry.ends_at <= Date.now()))) return { state: "expired" };
  const item = message.media?.[index];
  if (!item || (isPlainMedia(item) && part !== "full")) return { state: "failed" };
  const localPart = part === "poster" ? item.local?.poster ?? item.local?.feed : item.local?.[part];
  if (localPart) return { url: localPart, state: "ready" };
  if (item.stored) {
    const id = part === "poster" ? item.stored.poster ?? item.stored.feed : item.stored[part];
    const url = id ? photoUrl(id) : undefined;
    return url ? { url, state: "ready" } : { state: "loading" };
  }
  const remote = backend().chats;
  if (!remote?.media) return { state: "failed" };
  const k = key(chat.id, message.id, index, part);
  const known = cache.get(k);
  if (known) return known;
  if (cacheOnly) return { state: "loading" };
  const entry: Entry = { state: "loading" };
  cache.set(k, entry);
  remote.media(chat.id, message.id, index, part).then(
    (blob) => { if (cache.get(k) === entry) cache.set(k, { url: URL.createObjectURL(blob), state: "ready" }); },
    (error: Error) => { if (cache.get(k) === entry) cache.set(k, { state: /^410\b|expired/.test(error.message) ? "expired" : "failed" }); },
  ).finally(changed);
  return entry;
}
export function forgetChatMedia(chat: string, message: string) {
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
  const remote = backend().chats;
  if (remote?.media && !message.upload) return remote.media(chat.id, message.id, index, "full");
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
  return `SocialHub ${kind} ${stamp}.${extension(type, kind)}`;
}

/** Save the decrypted file with its name (web: a download). */
export async function downloadChatMedia(chat: Conversation, message: Message, index: number) {
  if (message.expiry) throw new Error("Disappearing media can’t be saved.");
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
  if (message.expiry) throw new Error("Disappearing media can’t be saved.");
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
    if (isVisual(item) || (item.kind === "file" && isPdf(item.filename, item.mime))) out.push({ message, index });
  });
  return out;
}

/** "0:42" (videos in bubbles and the viewer). */
export function mediaClock(seconds = 0) {
  const total = Math.max(0, Math.round(seconds));
  return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, "0")}`;
}
