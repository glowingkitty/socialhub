import type { PreparedPostMedia } from "./demo-post-media";
import type { Post } from "./types";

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
