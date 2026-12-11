import type { PreparedPostMedia } from "./demo-post-media";

type StoredBlob = Blob | { bytes: ArrayBuffer; type: string };
export type StoredPostMedia = Omit<PreparedPostMedia, "file" | "thumbnail" | "feed" | "poster" | "keyframes" | "document"> & {
  file: StoredBlob;
  thumbnail: StoredBlob;
  feed?: StoredBlob;
  poster?: StoredBlob;
  keyframes?: StoredBlob[];
  document?: { filename: string; file: StoredBlob };
};

const packed = new WeakMap<Blob, Promise<{ bytes: ArrayBuffer; type: string }>>();
function bytes(blob: Blob) {
  const prior = packed.get(blob);
  if (prior) return prior;
  const result = blob.arrayBuffer().then((bytes) => ({ bytes, type: blob.type }));
  packed.set(blob, result);
  return result;
}
const blob = (source: StoredBlob) => source instanceof Blob ? source : new Blob([source.bytes], { type: source.type });

/** Some WebKit storage contexts reject Blobs in IndexedDB. Store their bytes without changing their type. */
export async function packPostMedia(item: PreparedPostMedia): Promise<StoredPostMedia> {
  const { file, thumbnail, feed, poster, keyframes, document, ...info } = item;
  const full = await bytes(file);
  return {
    ...info,
    file: full,
    thumbnail: thumbnail === file ? full : await bytes(thumbnail),
    feed: feed && await bytes(feed),
    poster: poster && await bytes(poster),
    keyframes: keyframes && await Promise.all(keyframes.map(bytes)),
    document: document && { filename: document.filename, file: await bytes(document.file) },
  };
}

export function unpackPostMedia(item: StoredPostMedia): PreparedPostMedia {
  const { file, thumbnail, feed, poster, keyframes, document, ...info } = item;
  return {
    ...info,
    file: blob(file),
    thumbnail: blob(thumbnail),
    feed: feed && blob(feed),
    poster: poster && blob(poster),
    keyframes: keyframes?.map(blob),
    document: document && { filename: document.filename, file: blob(document.file) },
  };
}
