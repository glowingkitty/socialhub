import type { PreparedPostMedia } from "./demo-post-media";
import type { Post } from "./types";
import { changed } from "./store";

interface LocalPost {
  post: Post;
  media: PreparedPostMedia[];
}

export interface PostMediaView {
  kind: PreparedPostMedia["kind"];
  source: string;
  thumbnail: string;
  width: number;
  height: number;
  duration?: number;
}

const DB_NAME = "socialhub-ui-demo-posts";
const STORE = "posts";
const mediaByPost = new Map<string, PostMediaView[]>();
let pending: Promise<unknown> = Promise.resolve();

function transact<T>(mode: IDBTransactionMode, action: (store: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  const result = pending.then(async () => {
    const db = await new Promise<IDBDatabase>((resolve, reject) => {
      const request = indexedDB.open(DB_NAME, 1);
      request.onupgradeneeded = () => request.result.createObjectStore(STORE);
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
    try {
      return await new Promise<T>((resolve, reject) => {
        const transaction = db.transaction(STORE, mode);
        const request = action(transaction.objectStore(STORE));
        transaction.oncomplete = () => resolve(request.result);
        transaction.onabort = () => reject(request.error ?? transaction.error);
      });
    } finally {
      db.close();
    }
  });
  pending = result.catch(() => {});
  return result;
}

function register({ post, media }: LocalPost) {
  mediaByPost.set(post.id, media.map(({ kind, file, thumbnail, width, height, duration }) => ({
    kind,
    source: URL.createObjectURL(file),
    thumbnail: URL.createObjectURL(thumbnail),
    width,
    height,
    duration,
  })));
}

/** A media item of a real post as the core describes it (keys stay in the core). */
export interface RemoteMediaItem { index: number; mime: string; size: number; preview: boolean }
const remoteLoading = new Set<string>();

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

/** Decrypt a real post's media through the core (once per post) and show it like local media. */
export function registerRemoteMedia(postId: string, items: RemoteMediaItem[], load: (index: number, part: "full" | "preview") => Promise<ArrayBuffer>) {
  if (!items.length || mediaByPost.has(postId) || remoteLoading.has(postId)) return;
  remoteLoading.add(postId);
  void (async () => {
    const views: PostMediaView[] = [];
    for (const item of items) {
      const kind = item.mime.startsWith("video/") ? "video" as const : "image" as const;
      const full = new Blob([await load(item.index, "full")], { type: item.mime });
      const thumb = item.preview ? new Blob([await load(item.index, "preview")]) : full;
      const { width, height } = await measure(kind === "image" ? full : thumb);
      views.push({ kind, source: URL.createObjectURL(full), thumbnail: URL.createObjectURL(thumb), width, height });
    }
    mediaByPost.set(postId, views);
    changed();
  })().catch(() => {}).finally(() => remoteLoading.delete(postId));
}

/** Forget a real post's media (deleted post or signed out). */
export function forgetRemoteMedia(postId?: string) {
  for (const [id, media] of mediaByPost) {
    if (postId && id !== postId) continue;
    for (const { source, thumbnail } of media) {
      URL.revokeObjectURL(source);
      if (thumbnail !== source) URL.revokeObjectURL(thumbnail);
    }
    mediaByPost.delete(id);
  }
}

export function postMedia(post: Post): readonly PostMediaView[] {
  return mediaByPost.get(post.id) ?? [];
}

export async function loadLocalPosts() {
  const records = await transact<LocalPost[]>("readonly", (store) => store.getAll());
  for (const record of records) register(record);
  return records.map(({ post }) => post);
}

export async function storeLocalPost(post: Post, media: PreparedPostMedia[]) {
  const record = { post, media };
  await transact("readwrite", (store) => store.add(record, post.id));
  register(record);
}

export async function clearLocalPosts() {
  await transact("readwrite", (store) => store.clear());
  for (const media of mediaByPost.values()) {
    for (const { source, thumbnail } of media) {
      URL.revokeObjectURL(source);
      URL.revokeObjectURL(thumbnail);
    }
  }
  mediaByPost.clear();
}
