/**
 * Post attachments are prepared on this device as soon as they are attached, before any upload:
 * - Photos: orientation applied, re-encoded through a canvas (which drops EXIF/GPS) in three
 *   sizes: thumb (grid, 480 px), feed (cards, 1280 px) and full (viewer, 2560 px), never upscaled.
 * - Videos: transcoded to the post policy (`post-video.ts`), then a poster frame in the same
 *   three sizes and four JPEG keyframes so a public video can be checked without decoding video.
 */
import {
  FEED_MAX_BYTES, MAX_POST_FILE_BYTES, MAX_POST_IMAGES, MAX_POST_VIDEO_SECONDS, MAX_POST_VIDEO_SOURCE_BYTES,
  PHOTO_FEED_EDGE, PHOTO_FULL_EDGE, PHOTO_QUALITY, PHOTO_THUMB_EDGE, THUMB_MAX_BYTES,
} from "./post-media-limits";
import { VIDEO_TOO_LONG, VideoCanceled, processPostVideo } from "./post-video";

export { MAX_POST_FILE_BYTES, MAX_POST_IMAGES, MAX_POST_VIDEO_SECONDS } from "./post-media-limits";
export { VideoCanceled } from "./post-video";

export interface PreparedPostMedia {
  id: string;
  kind: "image" | "video";
  /** Photos: the full variant (2560 px). Videos: the processed MP4. */
  file: Blob;
  /** Grid size (480 px): photo, or the video's poster. */
  thumbnail: Blob;
  /** Feed size (1280 px): photo, or the video's poster. Older drafts may not have it. */
  feed?: Blob;
  /** Videos: the poster frame at full size (2560 px). */
  poster?: Blob;
  width: number;
  height: number;
  duration?: number;
  /** Videos: still frames (JPEG) so a public video can be checked without decoding video. */
  keyframes?: Blob[];
}

export const POST_MEDIA_ACCEPT = "image/jpeg,image/png,image/webp,image/gif,image/heic,image/heif,video/mp4,video/webm,video/quicktime,.jpg,.jpeg,.png,.webp,.gif,.heic,.heif,.mp4,.webm,.mov,.m4v";

function dimensions(width: number, height: number, maxEdge: number) {
  const scale = Math.min(1, maxEdge / Math.max(width, height));
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
}

function encode(canvas: HTMLCanvasElement, type: string, quality: number) {
  return new Promise<Blob>((resolve, reject) => {
    canvas.toBlob((blob) => blob ? resolve(blob) : reject(new Error("Couldn’t create a media preview.")), type, quality);
  });
}

/** Draw `source` at most `maxEdge` long and encode it; retries lower quality above `maxBytes`. */
async function renderFrame(source: CanvasImageSource, width: number, height: number, maxEdge: number, type: string, maxBytes = Infinity) {
  const canvas = document.createElement("canvas");
  Object.assign(canvas, dimensions(width, height, maxEdge));
  const context = canvas.getContext("2d");
  if (!context) throw new Error("Photos and video previews aren’t available here.");
  if (type === "image/jpeg") {
    // JPEG has no transparency: transparent pixels become white, not black.
    context.fillStyle = "#fff";
    context.fillRect(0, 0, canvas.width, canvas.height);
  }
  context.drawImage(source, 0, 0, canvas.width, canvas.height);
  let quality = PHOTO_QUALITY;
  let blob = await encode(canvas, type, quality);
  while (blob.size > maxBytes && quality > 0.4) {
    quality -= 0.12;
    blob = await encode(canvas, type, quality);
  }
  if (blob.size > maxBytes) throw new Error("This picture is too detailed to prepare. Try another one.");
  return blob;
}

/** Decode a photo with its orientation applied (EXIF/GPS are dropped when it is re-encoded). */
async function openImage(file: File): Promise<{ source: CanvasImageSource; width: number; height: number; dispose: () => void }> {
  try {
    const bitmap = await createImageBitmap(file, { imageOrientation: "from-image" });
    return { source: bitmap, width: bitmap.width, height: bitmap.height, dispose: () => bitmap.close() };
  } catch {
    const image = new Image();
    const url = URL.createObjectURL(file);
    try {
      image.src = url;
      await image.decode();
    } catch {
      URL.revokeObjectURL(url);
      throw new Error("This image couldn’t be opened on this device.");
    }
    return { source: image, width: image.naturalWidth, height: image.naturalHeight, dispose: () => URL.revokeObjectURL(url) };
  }
}

async function prepareImage(file: File) {
  const { source, width, height, dispose } = await openImage(file);
  try {
    // JPEG for photos; WebP keeps the transparency of PNG/WebP/GIF sources (PNG where the
    // browser can't encode WebP).
    const jpeg = file.type === "image/jpeg" || /\.jpe?g$/i.test(file.name) || /^image\/hei[cf]$/.test(file.type) || /\.hei[cf]$/i.test(file.name);
    const type = jpeg ? "image/jpeg" : "image/webp";
    const [full, feed, thumbnail] = await Promise.all([
      renderFrame(source, width, height, PHOTO_FULL_EDGE, type),
      renderFrame(source, width, height, PHOTO_FEED_EDGE, type, FEED_MAX_BYTES),
      renderFrame(source, width, height, PHOTO_THUMB_EDGE, type, THUMB_MAX_BYTES),
    ]);
    return { kind: "image" as const, file: full, feed, thumbnail, ...dimensions(width, height, PHOTO_FULL_EDGE) };
  } finally {
    dispose();
  }
}

function ready(video: HTMLVideoElement, event: "loadeddata" | "seeked") {
  return new Promise<void>((resolve, reject) => {
    const fail = () => finish(new Error("This video couldn’t be played on this device."));
    const done = () => finish();
    const timeout = window.setTimeout(fail, 12000);
    function finish(error?: Error) {
      clearTimeout(timeout);
      video.removeEventListener(event, done);
      video.removeEventListener("error", fail);
      if (error) reject(error);
      else resolve();
    }
    video.addEventListener(event, done);
    video.addEventListener("error", fail);
  });
}

/** Poster (three sizes), keyframes and duration of an already processed video. */
async function videoStills(file: Blob) {
  const video = document.createElement("video");
  const url = URL.createObjectURL(file);
  video.preload = "auto";
  video.muted = true;
  video.playsInline = true;
  try {
    const loaded = ready(video, "loadeddata");
    video.src = url;
    await loaded;
    // Some browser-recorded WebM files reveal their length only after a seek.
    if (video.duration === Infinity) {
      let seek = ready(video, "seeked");
      video.currentTime = 1e10;
      await seek;
      seek = ready(video, "seeked");
      video.currentTime = 0;
      await seek;
    }
    const { duration, videoWidth: width, videoHeight: height } = video;
    if (!width || !height || !Number.isFinite(duration) || duration <= 0)
      throw new Error("This video doesn’t have a playable picture and duration.");
    if (duration > MAX_POST_VIDEO_SECONDS + 0.5) throw new Error(VIDEO_TOO_LONG);
    const [poster, feed, thumbnail] = await Promise.all([
      renderFrame(video, width, height, PHOTO_FULL_EDGE, "image/jpeg"),
      renderFrame(video, width, height, PHOTO_FEED_EDGE, "image/jpeg", FEED_MAX_BYTES),
      renderFrame(video, width, height, PHOTO_THUMB_EDGE, "image/jpeg", THUMB_MAX_BYTES),
    ]);
    const keyframes: Blob[] = [];
    for (const share of [0.15, 0.4, 0.65, 0.9]) {
      const seek = ready(video, "seeked");
      video.currentTime = duration * share;
      await seek;
      keyframes.push(await renderFrame(video, width, height, 1024, "image/jpeg", THUMB_MAX_BYTES));
    }
    return { poster, feed, thumbnail, width, height, duration, keyframes };
  } finally {
    video.removeAttribute("src");
    video.load();
    URL.revokeObjectURL(url);
  }
}

export interface PrepareOptions {
  id?: string;
  /** 0…1 while a video is transcoded. */
  onProgress?: (share: number) => void;
  signal?: AbortSignal;
  /** Demo only: keep a WebM that this browser can't transcode (it never leaves the device). */
  keepWebm?: boolean;
}

export function isPostVideo(file: File) {
  return /^video\/(mp4|webm|quicktime)$/.test(file.type.toLowerCase()) || /\.(mp4|webm|mov|m4v)$/i.test(file.name);
}

export async function preparePostMedia(file: File, { id = crypto.randomUUID(), onProgress, signal, keepWebm }: PrepareOptions = {}): Promise<PreparedPostMedia> {
  const mime = file.type.toLowerCase();
  const isImage = /^image\/(jpeg|png|webp|gif|hei[cf])$/.test(mime) || /\.(jpe?g|png|webp|gif|hei[cf])$/i.test(file.name);
  const isVideo = isPostVideo(file);
  if (!isVideo && !isImage) throw new Error("Choose a JPEG, PNG, WebP, GIF, HEIC, MP4, WebM or MOV file.");
  if (!isVideo) {
    if (file.size > MAX_POST_FILE_BYTES) throw new Error("Each photo can be up to 40 MB.");
    return { id, ...(await prepareImage(file)) };
  }
  if (file.size > MAX_POST_VIDEO_SOURCE_BYTES) throw new Error("This video is too large.");
  const processed = await processPostVideo(file, { signal, keepWebm, onProgress: (share) => onProgress?.(share * 0.92) });
  if (signal?.aborted) throw new VideoCanceled();
  const stills = await videoStills(processed.file);
  if (signal?.aborted) throw new VideoCanceled();
  onProgress?.(1);
  return { id, kind: "video", file: processed.file, ...stills };
}

export const PROFILE_PHOTO_ACCEPT = "image/jpeg,image/png,image/webp,image/heic,image/heif,.jpg,.jpeg,.png,.webp,.heic,.heif";

/**
 * A profile photo, prepared on this device like a post photo (orientation applied, EXIF/GPS
 * dropped by the canvas re-encode): a thumb (≈480 px, avatars) and a large JPEG (≈1280 px,
 * the check and big views). The photo keeps its aspect ratio: the avatars crop it to a circle
 * with `object-fit: cover`, and the check sees the whole picture the person chose, so a face
 * off-centre is never cut away by a square crop here.
 */
export async function prepareProfilePhoto(file: File): Promise<{ thumb: Blob; large: Blob; width: number; height: number }> {
  if (!/^image\/(jpeg|png|webp|hei[cf])$/.test(file.type.toLowerCase()) && !/\.(jpe?g|png|webp|hei[cf])$/i.test(file.name))
    throw new Error("Choose a JPEG, PNG, WebP or HEIC photo.");
  if (file.size > MAX_POST_FILE_BYTES) throw new Error("A photo can be up to 40 MB.");
  const { source, width, height, dispose } = await openImage(file);
  try {
    const [large, thumb] = await Promise.all([
      renderFrame(source, width, height, PHOTO_FEED_EDGE, "image/jpeg", FEED_MAX_BYTES),
      renderFrame(source, width, height, PHOTO_THUMB_EDGE, "image/jpeg", THUMB_MAX_BYTES),
    ]);
    return { thumb, large, ...dimensions(width, height, PHOTO_FEED_EDGE) };
  } finally {
    dispose();
  }
}

export function mediaDuration(seconds: number) {
  const total = Math.max(1, Math.round(seconds));
  return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, "0")}`;
}
