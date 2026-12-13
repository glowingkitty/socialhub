import type { AiProvenance } from "./backend/media-provenance";
import { drawingOf, paintInk, type DrawingVectors, type InkStroke } from "./drawing";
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
import { videoTooLong, VideoCanceled, processPostVideo } from "./post-video";
import { t } from "./i18n";
import { PROFILE_PICTURE_MAX_BYTES, profilePictureSize, type ProfilePictureSize } from "./profile-picture-sizes";
import { cropInk, cropRect, croppedSize, HEADER_ASPECT, PICTURE_ASPECT, type CropPoint, type CropRect, type CropShape } from "./profile-crop";

export { MAX_POST_FILE_BYTES, MAX_POST_IMAGES, MAX_POST_VIDEO_SECONDS } from "./post-media-limits";
export { VideoCanceled } from "./post-video";

export interface PreparedPostMedia {
  id: string;
  kind: "image" | "video";
  document?: { filename: string; file: Blob; pages?: number };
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
  drawing?: DrawingVectors;
  fromCamera?: boolean;
  aiProvenance?: AiProvenance;
}

import { isSvgFile, svgImageSource } from "./svg-attachments";

export const POST_FILE_ACCEPT = ".pdf,.doc,.docx,.docm,.xls,.xlsx,.xlsm,.xlsb,.csv,.tsv,.txt,.md,.markdown,.ppt,.pptx,.pptm,.odt,.ods,.odp,.rtf,image/svg+xml,.svg";
export const POST_PHOTOS_ACCEPT = "image/jpeg,image/png,image/webp,image/gif,image/heic,image/heif,video/mp4,video/webm,video/quicktime,.jpg,.jpeg,.png,.webp,.gif,.heic,.heif,.mp4,.webm,.mov,.m4v";
export const POST_MEDIA_ACCEPT = `${POST_FILE_ACCEPT},${POST_PHOTOS_ACCEPT}`;

function dimensions(width: number, height: number, maxEdge: number) {
  const scale = Math.min(1, maxEdge / Math.max(width, height));
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
}

function encode(canvas: HTMLCanvasElement, type: string, quality: number) {
  return new Promise<Blob>((resolve, reject) => {
    canvas.toBlob((blob) => blob ? resolve(blob) : reject(new Error(t("composer.previewError"))), type, quality);
  });
}

/** Draw `source` at most `maxEdge` long and encode it; retries lower quality above `maxBytes`. */
function renderFrame(source: CanvasImageSource, width: number, height: number, maxEdge: number, type: string, maxBytes = Infinity) {
  return renderSized(source, dimensions(width, height, maxEdge), type, maxBytes);
}

/**
 * Draw `source` (or only its `rect`, in source pixels) at exactly `size` and encode it; retries
 * lower quality above `maxBytes`.
 */
async function renderSized(source: CanvasImageSource, size: { width: number; height: number }, type: string, maxBytes = Infinity, rect?: CropRect, ink?: InkStroke[]) {
  const canvas = document.createElement("canvas");
  Object.assign(canvas, size);
  const context = canvas.getContext("2d");
  if (!context) throw new Error(t("composer.previewUnavailable"));
  if (type === "image/jpeg") {
    // JPEG has no transparency: transparent pixels become white, not black.
    context.fillStyle = "#fff";
    context.fillRect(0, 0, canvas.width, canvas.height);
  }
  if (rect) context.drawImage(source, rect.x, rect.y, rect.width, rect.height, 0, 0, canvas.width, canvas.height);
  else context.drawImage(source, 0, 0, canvas.width, canvas.height);
  if (ink?.length) paintInk(context, ink, canvas.width, canvas.height);
  let quality = PHOTO_QUALITY;
  let blob = await encode(canvas, type, quality);
  while (blob.size > maxBytes && quality > 0.4) {
    quality -= 0.12;
    blob = await encode(canvas, type, quality);
  }
  if (blob.size > maxBytes) throw new Error(t("composer.pictureTooDetailed"));
  return blob;
}

/** Decode a photo with its orientation applied (EXIF/GPS are dropped when it is re-encoded). */
async function openImage(file: Blob): Promise<{ source: CanvasImageSource; width: number; height: number; dispose: () => void }> {
  const source = file instanceof File && isSvgFile(file) ? await svgImageSource(file) : file;
  try {
    const bitmap = await createImageBitmap(source, { imageOrientation: "from-image" });
    return { source: bitmap, width: bitmap.width, height: bitmap.height, dispose: () => bitmap.close() };
  } catch {
    const image = new Image();
    const url = URL.createObjectURL(source);
    try {
      image.src = url;
      await image.decode();
    } catch {
      URL.revokeObjectURL(url);
      throw new Error(t("composer.imageUnreadable"));
    }
    return { source: image, width: image.naturalWidth, height: image.naturalHeight, dispose: () => URL.revokeObjectURL(url) };
  }
}

/**
 * JPEG for photos; WebP keeps the transparency of PNG/WebP/GIF sources (PNG where the browser
 * can't encode WebP).
 */
export function postPhotoType(file: File): "image/jpeg" | "image/webp" {
  const jpeg = file.type === "image/jpeg" || /\.jpe?g$/i.test(file.name) || /^image\/hei[cf]$/.test(file.type) || /\.hei[cf]$/i.test(file.name);
  return jpeg ? "image/jpeg" : "image/webp";
}

async function prepareImage(file: File, photoType?: "image/jpeg" | "image/webp") {
  const { source, width, height, dispose } = await openImage(file);
  try {
    const type = photoType ?? postPhotoType(file);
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

/** Only when not even the container of a video can be read here. */
export const videoUnreadable = () => t("composer.videoUnreadable");
/** Where the stills of a video come from: the poster is the first frame, then four keyframes. */
const KEYFRAME_SHARES = [0.15, 0.4, 0.65, 0.9];
const KEYFRAME_EDGE = 1024;

interface VideoStills {
  poster: Blob; feed: Blob; thumbnail: Blob;
  width: number; height: number; duration: number;
  keyframes: Blob[];
}

class Unplayable extends Error {}

function withTimeout<T>(promise: Promise<T>, ms: number) {
  let timer = 0;
  return Promise.race([
    promise,
    new Promise<never>((_, reject) => { timer = window.setTimeout(() => reject(new Unplayable("timeout")), ms); }),
  ]).finally(() => clearTimeout(timer));
}

async function stillsFrom(frames: CanvasImageSource[], width: number, height: number, duration: number): Promise<VideoStills> {
  if (duration > MAX_POST_VIDEO_SECONDS + 0.5) throw new Error(videoTooLong());
  const [first, ...rest] = frames;
  const [poster, feed, thumbnail] = await Promise.all([
    renderFrame(first, width, height, PHOTO_FULL_EDGE, "image/jpeg"),
    renderFrame(first, width, height, PHOTO_FEED_EDGE, "image/jpeg", FEED_MAX_BYTES),
    renderFrame(first, width, height, PHOTO_THUMB_EDGE, "image/jpeg", THUMB_MAX_BYTES),
  ]);
  const keyframes: Blob[] = [];
  for (const frame of rest) keyframes.push(await renderFrame(frame, width, height, KEYFRAME_EDGE, "image/jpeg", THUMB_MAX_BYTES));
  return { poster, feed, thumbnail, width, height, duration, keyframes };
}

interface ContainerInfo { width: number; height: number; duration: number }

/**
 * Frames decoded with WebCodecs (`mediabunny`), rotation applied. This needs no `<video>`
 * element, so it works where the element only loads metadata until playback starts (iOS Safari,
 * notably in Low Power Mode) and where it can't play a codec that WebCodecs can decode.
 * Resolves with the container's size and duration even when no frame can be decoded.
 */
async function decodedStills(file: Blob): Promise<{ info: ContainerInfo; stills?: VideoStills }> {
  const mb = await import("mediabunny");
  const input = new mb.Input({ source: new mb.BlobSource(file), formats: mb.ALL_FORMATS });
  try {
    const track = await input.getPrimaryVideoTrack();
    if (!track) throw new Unplayable("no video track");
    const [width, height, duration, first] = await Promise.all([
      track.getDisplayWidth(), track.getDisplayHeight(), input.computeDuration(), track.getFirstTimestamp().catch(() => 0),
    ]);
    if (!width || !height || !Number.isFinite(duration) || duration <= 0) throw new Unplayable("no picture or duration");
    const info = { width, height, duration };
    if (duration > MAX_POST_VIDEO_SECONDS + 0.5) throw new Error(videoTooLong());
    if (!await track.canDecode().catch(() => false)) return { info };
    try {
      const size = dimensions(width, height, PHOTO_FULL_EDGE);
      const sink = new mb.CanvasSink(track, { width: size.width, height: size.height, fit: "fill" });
      const span = Math.max(0, duration - first);
      const times = [first, ...KEYFRAME_SHARES.map((share) => first + span * share)];
      const frames: CanvasImageSource[] = [];
      for await (const frame of sink.canvasesAtTimestamps(times)) if (frame) frames.push(frame.canvas as CanvasImageSource);
      if (!frames.length) return { info };
      return { info, stills: await stillsFrom(frames, width, height, duration) };
    } catch (error) {
      if (error instanceof Error && error.message === videoTooLong()) throw error;
      return { info };
    }
  } finally {
    input.dispose();
  }
}

function ready(video: HTMLVideoElement, event: "loadeddata" | "seeked", ms = 12000) {
  return new Promise<void>((resolve, reject) => {
    const fail = () => finish(new Unplayable(`video element: ${event}`));
    const done = () => finish();
    const timeout = window.setTimeout(fail, ms);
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

/** Frames through a `<video>` element, where WebCodecs can't decode this video. */
async function elementStills(file: Blob): Promise<VideoStills> {
  const video = document.createElement("video");
  const url = URL.createObjectURL(file);
  video.preload = "auto";
  video.muted = true;
  video.defaultMuted = true;
  video.playsInline = true;
  video.setAttribute("playsinline", "");
  video.setAttribute("muted", "");
  // iOS Safari may load nothing beyond metadata until playback starts: start it muted (inline
  // autoplay is allowed then) and pause at once.
  const nudge = window.setTimeout(() => { video.play().then(() => video.pause(), () => {}); }, 1500);
  try {
    const loaded = ready(video, "loadeddata");
    video.src = url;
    video.load();
    await loaded;
    clearTimeout(nudge);
    video.pause();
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
    if (!width || !height || !Number.isFinite(duration) || duration <= 0) throw new Unplayable("no picture or duration");
    if (duration > MAX_POST_VIDEO_SECONDS + 0.5) throw new Error(videoTooLong());
    const frames: CanvasImageSource[] = [];
    const grab = () => {
      const canvas = document.createElement("canvas");
      Object.assign(canvas, dimensions(width, height, PHOTO_FULL_EDGE));
      canvas.getContext("2d")?.drawImage(video, 0, 0, canvas.width, canvas.height);
      frames.push(canvas);
    };
    grab();
    for (const share of KEYFRAME_SHARES) {
      const seek = ready(video, "seeked");
      video.currentTime = duration * share;
      await seek;
      grab();
    }
    return await stillsFrom(frames, width, height, duration);
  } finally {
    clearTimeout(nudge);
    video.removeAttribute("src");
    video.load();
    URL.revokeObjectURL(url);
  }
}

/**
 * A plain poster (made by this code, no picture of the video) for a video that this browser can
 * read but not decode, e.g. HEVC where neither WebCodecs nor `<video>` decode it. The video is
 * still uploaded; devices that can play it show it as usual.
 */
async function placeholderStills({ width, height, duration }: ContainerInfo): Promise<VideoStills> {
  const size = dimensions(width, height, PHOTO_FULL_EDGE);
  const canvas = document.createElement("canvas");
  Object.assign(canvas, size);
  const context = canvas.getContext("2d");
  if (context) {
    const gradient = context.createLinearGradient(0, 0, size.width, size.height);
    gradient.addColorStop(0, "#3a3f4b");
    gradient.addColorStop(1, "#16181d");
    context.fillStyle = gradient;
    context.fillRect(0, 0, size.width, size.height);
    // No play symbol here: cards, grid tiles and the viewer add their own over every video.
  }
  return stillsFrom([canvas], width, height, duration);
}

/**
 * Poster (three sizes), keyframes and duration of an already processed video: decoded with
 * WebCodecs first, then through a `<video>` element, and a plain poster when this browser can
 * read the file but decode neither way (the upload goes on; the server needs only a preview).
 */
async function videoStills(file: Blob): Promise<VideoStills> {
  let info: ContainerInfo | undefined;
  try {
    const decoded = await withTimeout(decodedStills(file), 30000);
    if (decoded.stills) return decoded.stills;
    info = decoded.info;
  } catch (error) {
    if (error instanceof Error && error.message === videoTooLong()) throw error;
  }
  try {
    return await elementStills(file);
  } catch (error) {
    if (error instanceof Error && error.message === videoTooLong()) throw error;
    if (!info) throw new Error(videoUnreadable());
    return placeholderStills(info);
  }
}

export interface PrepareOptions {
  id?: string;
  /** 0…1 while a video is transcoded. */
  onProgress?: (share: number) => void;
  signal?: AbortSignal;
  /** Demo only: keep a WebM that this browser can't transcode (it never leaves the device). */
  keepWebm?: boolean;
  /** Photos: the output type, when `file` is an edited copy of another photo (photo-edit.ts). */
  photoType?: "image/jpeg" | "image/webp";
}

export function isPostVideo(file: File) {
  return /^video\/(mp4|webm|quicktime)$/.test(file.type.toLowerCase()) || /\.(mp4|webm|mov|m4v)$/i.test(file.name);
}

export async function preparePostMedia(file: File, { id = crypto.randomUUID(), onProgress, signal, keepWebm, photoType }: PrepareOptions = {}): Promise<PreparedPostMedia> {
  const mime = file.type.toLowerCase();
  const isImage = isSvgFile(file) || /^image\/(jpeg|png|webp|gif|hei[cf])$/.test(mime) || /\.(jpe?g|png|webp|gif|hei[cf])$/i.test(file.name);
  const isVideo = isPostVideo(file);
  if (!isVideo && !isImage) throw new Error(t("composer.chooseMediaType"));
  if (!isVideo) {
    if (file.size > MAX_POST_FILE_BYTES) throw new Error(t("composer.eachPhotoMax", { mb: Math.round(MAX_POST_FILE_BYTES / 1024 / 1024) }));
    return { id, ...(await prepareImage(file, photoType)), drawing: drawingOf(file) };
  }
  if (file.size > MAX_POST_VIDEO_SOURCE_BYTES) throw new Error(t("composer.videoTooLarge"));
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
    throw new Error(t("composer.choosePhotoType"));
  if (file.size > MAX_POST_FILE_BYTES) throw new Error(t("composer.photoMax", { mb: Math.round(MAX_POST_FILE_BYTES / 1024 / 1024) }));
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

export interface ProfilePicture { small: Blob; medium: Blob; large: Blob; width: number; height: number; aiProvenance?: AiProvenance }
export interface ProfileBackgroundPicture { card: Blob; header: Blob; width: number; height: number; aiProvenance?: AiProvenance }

/**
 * A picture opened on this device for the crop editor (docs/specs/profile-images.md "Crop
 * before upload"): the decoded picture with its orientation applied, and a local preview (JPEG,
 * ≤ 2048 px) the editor shows. Neither leaves the device; only the crop is prepared from it.
 */
export interface CropSource {
  source: CanvasImageSource;
  width: number;
  height: number;
  /** Object URL of the preview (revoked by `dispose`). */
  preview: string;
  dispose: () => void;
}

const CROP_PREVIEW_EDGE = 2048;

/**
 * Open a chosen file (checked: JPEG, PNG, WebP or HEIC up to 40 MB) or a saved picture
 * (`check: false`, Reposition) for the crop editor.
 */
export async function openCropSource(file: Blob, { check = true }: { check?: boolean } = {}): Promise<CropSource> {
  if (check) {
    const name = file instanceof File ? file.name : "";
    if (!/^image\/(jpeg|png|webp|hei[cf])$/.test(file.type.toLowerCase()) && !/\.(jpe?g|png|webp|hei[cf])$/i.test(name))
      throw new Error(t("composer.choosePhotoType"));
    if (file.size > MAX_POST_FILE_BYTES) throw new Error(t("composer.photoMax", { mb: Math.round(MAX_POST_FILE_BYTES / 1024 / 1024) }));
  }
  const { source, width, height, dispose } = await openImage(file);
  try {
    const preview = URL.createObjectURL(await renderSized(source, dimensions(width, height, CROP_PREVIEW_EDGE), "image/jpeg"));
    return { source, width, height, preview, dispose: () => { URL.revokeObjectURL(preview); dispose(); } };
  } catch (error) {
    dispose();
    throw error;
  }
}

/**
 * A profile picture from its square crop, in the three sizes (docs/specs/profile-images.md
 * "Sizes"; lib/profile-picture-sizes.ts): small ≈160, medium ≈1024 and large ≈2048 px squares,
 * never upscaled. Drawn from the crop only and re-encoded as JPEG through a canvas, so nothing
 * outside the crop and no EXIF or location leaves the device.
 */
export async function prepareProfilePictureCrop(picture: CropSource, point: CropPoint, strokes?: InkStroke[]): Promise<ProfilePicture> {
  const rect = cropRect(picture.width, picture.height, PICTURE_ASPECT, point);
  const side = Math.max(1, Math.round(Math.min(rect.width, rect.height)));
  const render = (size: ProfilePictureSize) =>
    renderSized(picture.source, profilePictureSize(side, side, size), "image/jpeg", PROFILE_PICTURE_MAX_BYTES[size], rect, strokes && cropInk(strokes, picture.width, picture.height, rect));
  const [small, medium, large] = await Promise.all([render("small"), render("medium"), render("large")]);
  return { small, medium, large, ...profilePictureSize(side, side, "large") };
}

/**
 * Profile background sizes (docs/specs/profile-images.md "Backgrounds"), both of the header crop
 * (`HEADER_ASPECT`): header ≈2048 px wide (the profile header and the full-screen view; 1600
 * before 5 Dec 2026) and card ≈1024 px high (People cards show its middle as a square; ≈640
 * before 7 Dec 2026, soft behind the iPad's and Mac's ≈420 pt grid tiles).
 */
export const BACKGROUND_CARD_EDGE = 1024;
export const BACKGROUND_HEADER_EDGE = 2048;
const BACKGROUND_MAX_BYTES = 3_500_000;

/**
 * A profile background from its header crop: only the cropped pixels, in the card and header
 * sizes, re-encoded as JPEG (no EXIF or location). Never upscaled.
 */
export async function prepareProfileBackgroundCrop(picture: CropSource, point: CropPoint, strokes?: InkStroke[]): Promise<ProfileBackgroundPicture> {
  const rect = cropRect(picture.width, picture.height, HEADER_ASPECT, point);
  const headerSize = croppedSize(rect, BACKGROUND_HEADER_EDGE);
  const cardSize = croppedSize(rect, Math.round(BACKGROUND_CARD_EDGE * HEADER_ASPECT));
  const ink = strokes && cropInk(strokes, picture.width, picture.height, rect);
  const [header, card] = await Promise.all([
    renderSized(picture.source, headerSize, "image/jpeg", BACKGROUND_MAX_BYTES, rect, ink),
    renderSized(picture.source, cardSize, "image/jpeg", THUMB_MAX_BYTES, rect, ink),
  ]);
  return { card, header, ...headerSize };
}

export function mediaDuration(seconds: number) {
  const total = Math.max(1, Math.round(seconds));
  return `${Math.floor(total / 60)}:${String(total % 60).padStart(2, "0")}`;
}

/** A saved contact uses a single image, bounded to the contact image size. */
export function prepareContactImageCrop(picture: CropSource, shape: CropShape, point: CropPoint, strokes?: InkStroke[]) {
  const rect = cropRect(picture.width, picture.height, shape === "picture" ? PICTURE_ASPECT : HEADER_ASPECT, point);
  return renderSized(picture.source, croppedSize(rect, 1024), "image/jpeg", Infinity, rect,
    strokes && cropInk(strokes, picture.width, picture.height, rect));
}
