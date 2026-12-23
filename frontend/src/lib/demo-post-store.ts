import { migrateClearDatabase, sealedValues } from "./secure-store";
import { packPostMedia, unpackPostMedia, type StoredPostMedia } from "./stored-post-media";
import type { PreparedPostMedia } from "./demo-post-media";
import type { PostAudioTranscript, PreparedPostAudio } from "./post-audio";
import type { Post } from "./types";
import { changed } from "./store";

interface LocalPost {
  post: Post;
  media: PreparedPostMedia[];
  audio?: PreparedPostAudio;
  scheduledAt?: string;
}

/**
 * One attachment as the UI shows it, in three sizes: `thumbnail` (grid), `feed` (cards) and
 * `source` (the viewer: full photo, or the video). `source` of a real post is empty until
 * `loadFullMedia` fetched it, which the viewer does on open.
 */
export interface PostMediaView {
  kind: PreparedPostMedia["kind"];
  source: string;
  feed: string;
  thumbnail: string;
  /** Videos: the poster at full size, when known. */
  poster?: string;
  width: number;
  height: number;
  duration?: number;
  document?: DocumentAttachment;
}

export interface DocumentAttachment {
  filename: string;
  size: number;
  mime: string;
  pages?: number | null;
  download: () => Promise<Blob>;
}

const DB_NAME = "socialhub-ui-demo-posts";
const STORE = "posts";
const mediaByPost = new Map<string, PostMediaView[]>();
export interface PostAudioView {
  duration: number;
  transcript: PostAudioTranscript;
  source: () => Promise<string>;
}
const audioByPost = new Map<string, PostAudioView & { revoke: () => void }>();

function registerAudio(id: string, duration: number, transcript: PostAudioTranscript, load: () => Promise<Blob>) {
  let url: string | undefined;
  let pending: Promise<string> | undefined;
  let active = true;
  audioByPost.get(id)?.revoke();
  audioByPost.set(id, {
    duration, transcript,
    source: () => pending ??= load().then((blob) => {
      if (!active) throw new Error("post_removed");
      return url = URL.createObjectURL(blob);
    }).catch((error) => { pending = undefined; throw error; }),
    revoke: () => { active = false; if (url) URL.revokeObjectURL(url); },
  });
}

export function postAudio(id: string): PostAudioView | undefined {
  return audioByPost.get(id);
}
// Sealed at rest (lib/secure-store.ts). Builds before 19 Dec 2026 kept own demo posts in clear in
// `socialhub-ui-demo-posts`; they are moved in once and that database is deleted.
const sealedPosts = sealedValues<StoredLocalPost>("socialhub-ui-demo-posts-v2", "socialhub-ui-demo-post");
let pending: Promise<unknown> = migrateClearDatabase(DB_NAME, STORE, (id, value) => sealedPosts.put(id, value as StoredLocalPost));
function serial<T>(action: () => Promise<T>): Promise<T> {
  const result = pending.then(action);
  pending = result.catch(() => {});
  return result;
}

/** Every stored own post (the data export). */
export function storedLocalPosts(): Promise<StoredLocalPost[]> {
  return serial(() => sealedPosts.list()).then((rows) => rows.map((r) => r.value));
}

function register({ post, media, audio }: LocalPost) {
  if (audio && !audioByPost.has(post.id)) registerAudio(post.id, audio.duration, audio.transcript, async () => audio.file);
  mediaByPost.set(post.id, media.map(({ kind, file, thumbnail, feed, poster, width, height, duration, document }) => {
    const source = URL.createObjectURL(file);
    return {
      kind,
      source,
      // Posts saved before feed variants existed show the full file in cards.
      feed: feed ? URL.createObjectURL(feed) : kind === "image" ? source : URL.createObjectURL(thumbnail),
      thumbnail: URL.createObjectURL(thumbnail),
      ...(poster ? { poster: URL.createObjectURL(poster) } : {}),
      width,
      height,
      duration,
      ...(document ? { document: {
        filename: document.filename, size: document.file.size, mime: document.file.type, pages: document.pages,
        download: async () => new Blob([document.file], { type: "application/octet-stream" }),
      } } : {}),
    };
  }));
}

function revoke(view: PostMediaView) {
  for (const url of new Set([view.source, view.feed, view.thumbnail, view.poster])) if (url) URL.revokeObjectURL(url);
}

/** A media item of a real post as the core describes it (keys stay in the core). */
export interface RemoteMediaItem { index: number; mime: string; size: number; preview: boolean; feed?: boolean; poster?: boolean; duration?: number; transcript?: PostAudioTranscript; document?: Omit<DocumentAttachment, "download"> | null }
export type RemoteMediaPart = "thumb" | "feed" | "poster" | "full" | "document";
const remoteLoading = new Set<string>();
const remoteFull = new Map<string, { items: RemoteMediaItem[]; load: (index: number, part: RemoteMediaPart) => Promise<ArrayBuffer>;
  publicVideo?: (index: number) => string; loading?: Promise<void> }>();

async function measure(blob: Blob) {
  try {
    const bitmap = await createImageBitmap(blob);
    const size = { width: bitmap.width, height: bitmap.height };
    bitmap.close();
    return size;
  } catch {
    return { width: 4, height: 3 };
  }
}

/**
 * Decrypt a real post's media through the core (once per post) and show it like local media:
 * the thumb first (grid, and its size reserves the card's space), then the feed variant. The full
 * photo or the video loads only when the viewer opens it (`loadFullMedia`).
 */
export function registerRemoteMedia(postId: string, items: RemoteMediaItem[], load: (index: number, part: RemoteMediaPart) => Promise<ArrayBuffer>,
  publicVideo?: (index: number) => string) {
  if (!items.length || mediaByPost.has(postId) || remoteLoading.has(postId)) return;
  const audio = items.find((item) => item.mime === "audio/wav");
  if (audio) registerAudio(postId, audio.duration ?? 0, audio.transcript ?? { text: "" },
    async () => new Blob([await load(audio.index, "full")], { type: audio.mime }));
  items = items.filter((item) => !item.mime.startsWith("audio/"));
  // A refreshed feed (or a reopened profile) registers the post again: a failed post tries once more.
  if (remoteFailed.delete(postId)) changed();
  remoteFull.set(postId, { items, load, publicVideo });
  loadRemoteThumbs(postId);
}

/**
 * Media that could not be loaded is never left as a silent placeholder (Marco, 12 Dec 2026): a
 * failure is tried again twice (2 s, then 8 s), then the card says "not available" with
 * Try again. A post whose media the server no longer has (gone, expired) says so at once.
 */
const RETRY_DELAYS = [2_000, 8_000];
const remoteFailed = new Set<string>();
const remoteAttempts = new Map<string, number>();
const retryTimers = new Map<string, ReturnType<typeof setTimeout>>();

/** The error says the media is gone for good (deleted, expired, unknown or damaged). */
export function mediaGone(error: unknown): boolean {
  const text = error instanceof Error ? error.message : String(error);
  return /\b(?:404|410)\b|expired|unavailable|not_found|unknown_media|integrity_failed/.test(text);
}

function remoteFailedOnce(postId: string, error: unknown) {
  const attempt = (remoteAttempts.get(postId) ?? 0) + 1;
  remoteAttempts.set(postId, attempt);
  const delay = RETRY_DELAYS[attempt - 1];
  if (delay === undefined || mediaGone(error)) {
    remoteFailed.add(postId);
    changed();
    return;
  }
  clearTimeout(retryTimers.get(postId));
  retryTimers.set(postId, setTimeout(() => {
    retryTimers.delete(postId);
    loadRemoteThumbs(postId);
  }, delay));
}

/** The card's Try again: start over (three more attempts). */
export function retryRemoteMedia(postId: string) {
  remoteAttempts.delete(postId);
  if (remoteFailed.delete(postId)) changed();
  loadRemoteThumbs(postId);
}

/** A real post whose media could not be loaded after its retries: the card says so. */
export function mediaUnavailable(post: Pick<Post, "id">): boolean {
  return remoteFailed.has(post.id) && !mediaByPost.has(post.id);
}

function loadRemoteThumbs(postId: string) {
  const remote = remoteFull.get(postId);
  if (!remote || mediaByPost.has(postId) || remoteLoading.has(postId)) return;
  const { items, load, publicVideo } = remote;
  remoteLoading.add(postId);
  void (async () => {
    const views: PostMediaView[] = [];
    for (const item of items) {
      const kind = item.mime.startsWith("video/") ? "video" as const : "image" as const;
      // Posts from before the variants: the full photo stands in for the missing sizes.
      const small = item.preview || item.feed || kind === "video";
      const full = small ? undefined : new Blob([await load(item.index, "full")], { type: item.mime });
      const part = item.preview ? "thumb" : item.feed ? "feed" : item.poster ? "poster" : undefined;
      const thumb = full ?? (part ? new Blob([await load(item.index, part)]) : undefined);
      const { width, height } = thumb ? await measure(thumb) : { width: 4, height: 3 };
      const thumbnail = thumb ? URL.createObjectURL(thumb) : "";
      const source = full ? URL.createObjectURL(full) : (kind === "video" ? publicVideo?.(item.index) ?? "" : "");
      const document = item.document ? {
        ...item.document, download: async () => new Blob([await load(item.index, "document")], { type: "application/octet-stream" }),
      } : undefined;
      views.push({ kind, source, feed: thumbnail, thumbnail, width, height, document });
    }
    if (remoteFull.get(postId) !== remote) {
      views.forEach(revoke);
      return;
    }
    mediaByPost.set(postId, views);
    remoteAttempts.delete(postId);
    remoteFailed.delete(postId);
    changed();
    // Feed sizes replace the thumbs in the cards (the thumb stays underneath as the blur-up).
    for (const [position, item] of items.entries()) {
      if (!item.feed) continue;
      const feed = URL.createObjectURL(new Blob([await load(item.index, "feed")]));
      const current = mediaByPost.get(postId);
      if (!current) { URL.revokeObjectURL(feed); return; }
      current[position] = { ...current[position], feed };
      mediaByPost.set(postId, [...current]);
      changed();
    }
  })().then(() => remoteLoading.delete(postId), (error) => {
    remoteLoading.delete(postId);
    // The thumbs failed: try again (or say "not available"); a feed size that failed after the
    // thumbs showed keeps the thumb.
    if (!mediaByPost.has(postId) && remoteFull.get(postId) === remote) remoteFailedOnce(postId, error);
  });
}

/** The viewer opened this post: fetch the full photos (or the video and its full poster). */
export function loadFullMedia(postId: string): Promise<void> {
  const remote = remoteFull.get(postId);
  if (!remote) return Promise.resolve();
  return remote.loading ??= (async () => {
    for (const item of remote.items) {
      const position = remote.items.indexOf(item);
      const view = mediaByPost.get(postId)?.[position];
      if (!view || view.source) continue;
      const kind = item.mime.startsWith("video/") ? "video" : "image";
      const poster = kind === "video" && item.poster ? URL.createObjectURL(new Blob([await remote.load(item.index, "poster")])) : undefined;
      const source = URL.createObjectURL(new Blob([await remote.load(item.index, "full")], { type: item.mime }));
      const current = mediaByPost.get(postId);
      if (!current) {
        URL.revokeObjectURL(source);
        if (poster) URL.revokeObjectURL(poster);
        return;
      }
      current[position] = { ...current[position], source, ...(poster ? { poster } : {}) };
      mediaByPost.set(postId, [...current]);
      changed();
    }
  })().catch(() => { remote.loading = undefined; });
}

/** Forget a real post's media (deleted post or signed out). */
export function forgetRemoteMedia(postId?: string) {
  for (const [id, audio] of audioByPost) {
    if (postId && id !== postId) continue;
    audio.revoke();
    audioByPost.delete(id);
  }
  for (const [id, media] of mediaByPost) {
    if (postId && id !== postId) continue;
    media.forEach(revoke);
    mediaByPost.delete(id);
    remoteFull.delete(id);
  }
  for (const id of [...remoteFull.keys(), ...remoteFailed, ...retryTimers.keys()]) {
    if (postId && id !== postId) continue;
    remoteFull.delete(id);
    remoteFailed.delete(id);
    remoteAttempts.delete(id);
    clearTimeout(retryTimers.get(id));
    retryTimers.delete(id);
  }
}

/**
 * Every photo and video of a post at the quality stored for it (photos: the full variant;
 * videos: the processed MP4). Real posts: the stored bytes, decrypted through the core (the same
 * bytes every viewer gets). Posts made in this demo: the prepared files kept in this browser.
 */
export async function postMediaFiles(postId: string): Promise<{ kind: PostMediaView["kind"]; blob: Blob; filename?: string }[]> {
  const remote = remoteFull.get(postId);
  const out: { kind: PostMediaView["kind"]; blob: Blob; filename?: string }[] = [];
  if (remote) {
    for (const item of remote.items) {
      if (item.document) out.push({ kind: "image", filename: item.document.filename, blob: new Blob([await remote.load(item.index, "document")], { type: "application/octet-stream" }) });
      else out.push({ kind: item.mime.startsWith("video/") ? "video" : "image", blob: new Blob([await remote.load(item.index, "full")], { type: item.mime }) });
    }
    return out;
  }
  for (const view of mediaByPost.get(postId) ?? []) {
    if (view.document) out.push({ kind: view.kind, filename: view.document.filename, blob: await view.document.download() });
    else out.push({ kind: view.kind, blob: await (await fetch(view.source)).blob() });
  }
  return out;
}

export function postMedia(post: Pick<Post, "id">): readonly PostMediaView[] {
  return mediaByPost.get(post.id) ?? [];
}

/**
 * Media of a real post that is still decrypting (its descriptors arrived, its thumbs not yet):
 * cards reserve a media box for it so the feed does not jump when the thumb lands.
 */
export function pendingMediaCount(post: Post): number {
  return mediaByPost.has(post.id) ? 0 : remoteFull.get(post.id)?.items.length ?? 0;
}

/**
 * Previews and fixtures only: show plain URLs as the attachments of a post (multi-photo and
 * video states without files or the core). Real and local posts register through their own paths.
 */
export function showFixtureMedia(postId: string, views: PostMediaView[]) {
  mediaByPost.set(postId, views);
}

type StoredLocalPost = Omit<LocalPost, "media" | "audio"> & {
  media: StoredPostMedia[];
  audio?: Omit<PreparedPostAudio, "file"> & { bytes: ArrayBuffer };
};
function unpackLocalPost(record: StoredLocalPost): LocalPost {
  const { audio, ...rest } = record;
  return { ...rest, media: record.media.map(unpackPostMedia),
    audio: audio && { id: audio.id, kind: audio.kind, duration: audio.duration, transcript: audio.transcript,
      file: new Blob([audio.bytes], { type: "audio/wav" }) },
  };
}

export async function loadLocalPosts() {
  const records = await storedLocalPosts();
  const posts = records.filter(({ scheduledAt }) => !scheduledAt || Date.parse(scheduledAt) <= Date.now());
  for (const record of posts) {
    if (!mediaByPost.has(record.post.id)) register(unpackLocalPost(record));
  }
  return posts.map(({ post }) => post);
}

/** This browser's posts that are still scheduled, with their media ready to show (the Posts
 * screen's "Your scheduled post"). */
export async function loadScheduledLocalPosts(): Promise<{ post: Post; at: string }[]> {
  const records = await storedLocalPosts();
  const waiting = records.filter(({ scheduledAt }) => scheduledAt && Date.parse(scheduledAt) > Date.now());
  for (const record of waiting) {
    if (!mediaByPost.has(record.post.id)) register(unpackLocalPost(record));
  }
  return waiting.map(({ post, scheduledAt }) => ({ post, at: scheduledAt! }));
}

export async function storeLocalPost(post: Post, media: PreparedPostMedia[], audio?: PreparedPostAudio, scheduledAt?: string) {
  const clip = audio && { id: audio.id, kind: audio.kind, duration: audio.duration, transcript: audio.transcript,
    bytes: await audio.file.arrayBuffer() };
  const record = { post, media, audio: clip, scheduledAt };
  const packed = await Promise.all(media.map(packPostMedia));
  await serial(() => sealedPosts.put(post.id, { ...record, media: packed } as StoredLocalPost));
  if (!scheduledAt) register({ post, media, audio });
}

export async function editLocalSchedule(id: string, changes?: { text: string; due_at: string }) {
  await serial(async () => {
    const row = await sealedPosts.get(id);
    if (!row?.scheduledAt || Date.parse(row.scheduledAt) <= Date.now()) return;
    if (!changes) await sealedPosts.delete(id);
    else await sealedPosts.put(id, { ...row, scheduledAt: changes.due_at,
      post: { ...row.post, text: changes.text, createdAt: changes.due_at } });
  });
}

export async function clearLocalPosts() {
  await serial(() => sealedPosts.clear());
  forgetRemoteMedia();
}
