/**
 * Videos for posts, prepared on this device before anything is uploaded: at most 1080p and 30 fps,
 * H.264 at 4.5 Mbps (2.5 Mbps up to 720p, never above the source), a key frame every 2 s, AAC audio
 * (Opus, or the source audio as is, where this browser can't encode AAC), MP4 with the index at the
 * front, and no metadata (location, device, dates). A source already within that policy is only
 * remuxed, which drops its metadata without re-encoding.
 *
 * Encoding uses WebCodecs through `mediabunny` (MPL-2.0), loaded on demand so the main bundle
 * doesn't carry it. Without an H.264 encoder, a small video's own streams are remuxed into a new
 * MP4 (no metadata, nothing re-encoded). The original file itself is never uploaded (owner
 * decision, 30 Nov 2026); the shared core also clears what a muxer writes (dates, handler names)
 * before encrypting (docs/specs/posting.md "Media metadata").
 */
import { MAX_POST_VIDEO_SECONDS } from "./post-media-limits";
import { t } from "./i18n";

export const VIDEO_LONG_EDGE = 1920;
export const VIDEO_SHORT_EDGE = 1080;
export const VIDEO_MAX_FPS = 30;
export const VIDEO_BITRATE = 4_500_000;
export const VIDEO_BITRATE_720P = 2_500_000;
export const VIDEO_KEYFRAME_SECONDS = 2;
/** Without an H.264 encoder, a video's own streams are remuxed only up to this size. */
export const ORIGINAL_VIDEO_MAX_BYTES = 100 * 1024 * 1024;

/** The error messages, in the current language (compared by text: call them, don't keep them). */
export const videoUnsupported = () => t("composer.videoUnsupported");
export const videoTooLong = () => t("composer.videoTooLong", { minutes: Math.round(MAX_POST_VIDEO_SECONDS / 60) });

export class VideoCanceled extends Error {
  constructor() { super("canceled"); this.name = "AbortError"; }
}

/** The output size for a source of this display size: never upscaled, even dimensions. */
export function targetVideoSize(width: number, height: number, shortEdge = VIDEO_SHORT_EDGE) {
  const long = Math.max(width, height), short = Math.min(width, height);
  const scale = Math.min(1, VIDEO_LONG_EDGE / long, shortEdge / short);
  const even = (value: number) => Math.max(2, Math.floor(value * scale / 2) * 2);
  return scale === 1 ? { width, height, scaled: false } : { width: even(width), height: even(height), scaled: true };
}

/** The bitrate for this output size, never above the source's. */
export function targetVideoBitrate(width: number, height: number, sourceBitrate?: number) {
  const target = Math.min(width, height) <= 720 ? VIDEO_BITRATE_720P : VIDEO_BITRATE;
  return sourceBitrate && Number.isFinite(sourceBitrate) && sourceBitrate > 0 ? Math.min(target, Math.round(sourceBitrate)) : target;
}

const isMp4OrMov = (file: Blob & { name?: string }) =>
  /^video\/(mp4|quicktime)$/i.test(file.type) || /\.(mp4|mov|m4v)$/i.test(file.name ?? "");

const isWebm = (file: Blob & { name?: string }) => /^video\/webm$/i.test(file.type) || /\.webm$/i.test(file.name ?? "");

let allowWebm = false;
/**
 * Demo only: a browser-recorded WebM this browser can't convert stays as it is (demo media never
 * leave this device). Everywhere else a video that can't be converted or remuxed is refused.
 */
function unconverted(file: Blob & { name?: string }, duration?: number): { file: Blob; transcoded: boolean } {
  if (duration !== undefined && duration > MAX_POST_VIDEO_SECONDS + 0.5) throw new Error(videoTooLong());
  if (allowWebm && isWebm(file) && file.size <= ORIGINAL_VIDEO_MAX_BYTES) return { file, transcoded: false };
  throw new Error(videoUnsupported());
}

/** Less than this looks bad at any size. */
const SMALLEST_BITRATE = 500_000;
const SMALL_AUDIO = 96_000;
/** Size and bitrate of a version of at most `maxBytes`; null: too long to look good in that. */
export function smallerVideo(maxBytes: number, seconds = NaN) {
  if (!(seconds > 0)) return null;
  const bitrate = Math.floor(maxBytes * 8 * 0.94 / seconds) - SMALL_AUDIO;
  if (bitrate < SMALLEST_BITRATE) return null;
  return { bitrate: Math.min(bitrate, VIDEO_BITRATE), shortEdge: bitrate >= 2_500_000 ? 1080 : bitrate >= 1_200_000 ? 720 : 480 };
}

export interface VideoProgressOptions {
  /** A smaller version of at most about this many bytes (`smallerVideo`). */
  maxBytes?: number;
  onProgress?: (share: number) => void;
  signal?: AbortSignal;
  /** Demo only (media stays on this device): keep a browser-recorded WebM when it can't be transcoded. */
  keepWebm?: boolean;
}

/**
 * Transcode or remux `file` to the post policy. Resolves with the MP4 to upload; rejects with a
 * readable message, or `VideoCanceled` when `signal` aborts.
 */
export async function processPostVideo(file: Blob & { name?: string }, options: VideoProgressOptions = {}) {
  allowWebm = !!options.keepWebm;
  try {
    return await convert(file, options);
  } catch (error) {
    if (error instanceof VideoCanceled || (error instanceof Error && (error.message === videoTooLong() || error.message === videoUnsupported()))) throw error;
    return unconverted(file);
  }
}

async function convert(file: Blob & { name?: string }, { onProgress, signal, maxBytes }: VideoProgressOptions) {
  if (signal?.aborted) throw new VideoCanceled();
  let mb: typeof import("mediabunny");
  try {
    mb = await import("mediabunny");
  } catch {
    return unconverted(file);
  }
  const input = new mb.Input({ source: new mb.BlobSource(file), formats: mb.ALL_FORMATS });
  try {
    const duration = await input.computeDuration().catch(() => NaN);
    if (Number.isFinite(duration) && duration > MAX_POST_VIDEO_SECONDS + 0.5) throw new Error(videoTooLong());
    const video = await input.getPrimaryVideoTrack().catch(() => null);
    if (!video) return unconverted(file, duration);
    const [codec, width, height, stats] = await Promise.all([
      video.getCodec(), video.getDisplayWidth(), video.getDisplayHeight(),
      video.computePacketStats(120).catch(() => null),
    ]);
    const small = maxBytes ? smallerVideo(maxBytes, duration) : null;
    if (maxBytes && !small) throw new Error(videoUnsupported());
    const size = targetVideoSize(width, height, small?.shortEdge);
    const fps = stats?.averagePacketRate ?? 0;
    const bitrate = small?.bitrate ?? targetVideoBitrate(size.width, size.height, stats?.averageBitrate);
    const tooFast = fps > VIDEO_MAX_FPS + 0.5;
    const withinPolicy = !small && codec === "avc" && !size.scaled && !tooFast
      && !!stats && stats.averageBitrate <= (Math.min(size.width, size.height) <= 720 ? VIDEO_BITRATE_720P : VIDEO_BITRATE) * 1.15;
    const audio = await input.getPrimaryAudioTrack().catch(() => null);
    const audioCodec = audio ? await audio.getCodec().catch(() => null) : null;

    const quality = new mb.Quality(bitrate);
    // Without an H.264 encoder: the source's own streams in a new MP4 (small videos only).
    const remuxOnly = !withinPolicy && !await mb.canEncodeVideo("avc", { width: size.width, height: size.height, quality }).catch(() => false);
    if (remuxOnly && small) throw new Error(videoUnsupported());
    if (remuxOnly && (file.size > ORIGINAL_VIDEO_MAX_BYTES || !isMp4OrMov(file))) return unconverted(file, duration);
    let audioOptions: import("mediabunny").ConversionAudioOptions = {};
    if (audio && small) {
      const quality = new mb.Quality(SMALL_AUDIO);
      for (const codec of ["aac", "opus"] as const) {
        if (!await mb.canEncodeAudio(codec, { quality }).catch(() => false)) continue;
        audioOptions = { codec, quality, forceTranscode: true };
        break;
      }
    } else if (audio && audioCodec !== "aac") {
      if (await mb.canEncodeAudio("aac", { quality: new mb.Quality(128_000) }).catch(() => false))
        audioOptions = { codec: "aac", quality: new mb.Quality(128_000) };
      else if (await mb.canEncodeAudio("opus", { quality: new mb.Quality(96_000) }).catch(() => false))
        audioOptions = { codec: "opus", quality: new mb.Quality(96_000) };
      // Otherwise the source audio is copied as is, where MP4 can carry it.
    }
    const output = new mb.Output({ format: new mb.Mp4OutputFormat({ fastStart: "in-memory" }), target: new mb.BufferTarget() });
    const conversion = await mb.Conversion.init({
      input,
      output,
      video: withinPolicy || remuxOnly ? {} : {
        codec: "avc",
        ...(size.scaled ? { width: size.width, height: size.height, fit: "fill" as const } : {}),
        ...(tooFast ? { frameRate: VIDEO_MAX_FPS } : {}),
        quality,
        keyFrameInterval: VIDEO_KEYFRAME_SECONDS,
        forceTranscode: true,
      },
      audio: audioOptions,
      // No descriptive metadata: no location, device or dates.
      tags: {},
      showWarnings: false,
    });
    const lostTrack = conversion.discardedTracks.some(({ reason }) => reason !== "discarded_by_user");
    if (!conversion.isValid || lostTrack) return unconverted(file, duration);
    const abort = () => { void conversion.cancel(); };
    signal?.addEventListener("abort", abort, { once: true });
    conversion.onProgress = (share) => onProgress?.(Math.max(0, Math.min(1, share)));
    try {
      await conversion.execute();
    } catch (error) {
      if (signal?.aborted || error instanceof mb.ConversionCanceledError) throw new VideoCanceled();
      return unconverted(file, duration);
    } finally {
      signal?.removeEventListener("abort", abort);
    }
    const buffer = output.target.buffer;
    if (!buffer) return unconverted(file, duration);
    return { file: new Blob([buffer], { type: "video/mp4" }), transcoded: !withinPolicy && !remuxOnly };
  } finally {
    input.dispose();
  }
}
