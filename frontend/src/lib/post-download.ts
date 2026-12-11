/**
 * "Download" on the author's own posts (owner decision, 30 Nov 2026; docs/specs/posting.md
 * "Media metadata"): every photo and video at the quality stored for the post (photos: the full
 * 2560 px variant; videos: the processed MP4). These are the stored bytes, the same every viewer
 * gets: no metadata, only the AI marker where the public check found AI. No original is kept
 * anywhere, so there is nothing larger to offer. One item saves as its file; several save as one
 * ZIP with a file per item.
 */
import { postMediaFiles } from "./demo-post-store";
import { postCreatedAt } from "./post-time";
import { buildZip } from "./privacy/zip";
import type { Post } from "./types";
import { t } from "./i18n";

type Kind = "image" | "video";

/** The menu label: "Download photo", "Download videos", "Download photos and videos", … */
export function downloadLabel(kinds: readonly Kind[]): string {
  const photos = kinds.filter((kind) => kind === "image").length;
  const videos = kinds.length - photos;
  if (photos && videos) return t("composer.downloadBoth");
  if (videos) return t(videos === 1 ? "composer.downloadVideo" : "composer.downloadVideos");
  return t(photos === 1 ? "composer.downloadPhoto" : "composer.downloadPhotos");
}

const EXT: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "image/gif": "gif", "video/mp4": "mp4", "video/quicktime": "mov", "video/webm": "webm" };

/** The type from the first bytes (decrypted blobs of real posts carry the manifest's type). */
async function typeOf(blob: Blob, kind: Kind) {
  if (EXT[blob.type]) return blob.type;
  const head = new Uint8Array(await blob.slice(0, 12).arrayBuffer());
  const ascii = (from: number, to: number) => String.fromCharCode(...head.subarray(from, to));
  if (head[0] === 0xff && head[1] === 0xd8) return "image/jpeg";
  if (head[0] === 0x89 && ascii(1, 4) === "PNG") return "image/png";
  if (ascii(0, 4) === "RIFF" && ascii(8, 12) === "WEBP") return "image/webp";
  return kind === "video" ? "video/mp4" : "image/jpeg";
}

/** "2026-11-30 14-05" in local time. */
function stamp(post: Post) {
  const when = new Date(postCreatedAt(post) ?? Date.now());
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${when.getFullYear()}-${pad(when.getMonth() + 1)}-${pad(when.getDate())} ${pad(when.getHours())}-${pad(when.getMinutes())}`;
}

/** The files a download of this post gives, named "SocialHub photo 2026-11-30 14-05 2.jpg". */
export async function postDownloadFiles(post: Post): Promise<{ name: string; blob: Blob }[]> {
  const files = await postMediaFiles(post.id);
  if (!files.length) throw new Error("media_not_found");
  const when = stamp(post);
  return Promise.all(files.map(async ({ kind, blob, filename }, index) => {
    if (filename) return { name: filename, blob };
    const type = await typeOf(blob, kind);
    const typed = blob.type === type ? blob : new Blob([blob], { type });
    const number = files.length > 1 ? ` ${index + 1}` : "";
    return { name: `SocialHub ${kind === "video" ? "video" : "photo"} ${when}${number}.${EXT[type]}`, blob: typed };
  }));
}

export function savePostFile(blob: Blob, name: string) {
  const href = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = href;
  link.download = name;
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(href), 1000);
}

/** Save the post's photos and videos: one file, or one ZIP with a file per item. */
export async function downloadPostMedia(post: Post) {
  const files = await postDownloadFiles(post);
  if (files.length === 1) return savePostFile(files[0].blob, files[0].name);
  const zip = await buildZip(files.map(({ name, blob }) => ({ path: name, data: blob })));
  savePostFile(new Blob([zip], { type: "application/zip" }), `SocialHub post ${stamp(post)}.zip` /* i18n-ignore: generated file name */);
}
