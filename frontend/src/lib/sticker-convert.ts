/**
 * Sticker preparation on the device (docs/specs/stickers.md): own stickers are made square at
 * 512 px with their transparency kept; Telegram files are checked and get a first frame and,
 * for video stickers, an animated PNG for browsers that cannot play VP9 with alpha (Safari).
 * Thin browser APIs only (canvas, <video>, Compression Streams); the core encrypts and stores.
 */
export type StickerFormat = "webp" | "png" | "apng" | "gif" | "tgs" | "webm";

export const STICKER_PX = 512;
/** Largest stored part; the server allows 2 MiB of ciphertext per object. */
export const MAX_PART_BYTES = 2 * 1024 * 1024 - 8192;
/** Image types an own sticker can be made from. */
export const OWN_STICKER_TYPES = "image/png,image/webp,image/gif,image/jpeg,image/heic,image/heif,image/avif";

export interface PreparedPart { blob: Blob; width: number; height: number }
export interface PreparedSticker { main: PreparedPart; format: StickerFormat; still?: PreparedPart; anim?: PreparedPart }

export class StickerError extends Error {}

/** The sticker type from its first bytes (the core checks the same). */
export function sniff(bytes: Uint8Array<ArrayBuffer>): StickerFormat | null {
  const ascii = (from: number, to: number) => String.fromCharCode(...bytes.subarray(from, to));
  if (bytes.length >= 12 && ascii(0, 4) === "RIFF" && ascii(8, 12) === "WEBP") return "webp";
  if (bytes[0] === 0x89 && ascii(1, 4) === "PNG") {
    const head = ascii(0, Math.min(bytes.length, 4096));
    return head.includes("acTL") ? "apng" : "png";
  }
  if (ascii(0, 4) === "GIF8") return "gif";
  if (bytes[0] === 0x1f && bytes[1] === 0x8b) return "tgs";
  if (bytes[0] === 0x1a && bytes[1] === 0x45 && bytes[2] === 0xdf && bytes[3] === 0xa3) return "webm";
  return null;
}

/** Whether a GIF has more than one frame (graphic control extensions before images). */
export function animatedGif(bytes: Uint8Array<ArrayBuffer>): boolean {
  let frames = 0;
  for (let i = 0; i < bytes.length - 2; i++) {
    if (bytes[i] === 0x21 && bytes[i + 1] === 0xf9 && bytes[i + 2] === 0x04 && ++frames > 1) return true;
  }
  return false;
}

function canvas(width: number, height: number) {
  const c = document.createElement("canvas");
  c.width = width;
  c.height = height;
  return c;
}
function toBlob(c: HTMLCanvasElement, type: string, quality?: number) {
  return new Promise<Blob>((resolve, reject) => c.toBlob((b) => (b ? resolve(b) : reject(new StickerError("convert_failed"))), type, quality));
}
/** Draws a source into a transparent square, contained and centred. */
function square(source: CanvasImageSource, width: number, height: number, px = STICKER_PX) {
  const c = canvas(px, px);
  const scale = Math.min(px / width, px / height);
  const w = Math.round(width * scale);
  const h = Math.round(height * scale);
  c.getContext("2d")!.drawImage(source, Math.round((px - w) / 2), Math.round((px - h) / 2), w, h);
  return c;
}
/** WebP where the browser can encode it (Chromium, Firefox), else PNG (Safari); both keep alpha. */
async function stickerImage(c: HTMLCanvasElement): Promise<PreparedPart> {
  let blob = await toBlob(c, "image/webp", 0.9);
  if (blob.type !== "image/webp") blob = await toBlob(c, "image/png");
  return { blob, width: c.width, height: c.height };
}

/** An own sticker from a photo, cut-out or image on this device: square, 512 px, alpha kept. */
export async function prepareOwnSticker(file: Blob): Promise<PreparedSticker> {
  const bytes = new Uint8Array(await file.arrayBuffer());
  let bitmap: ImageBitmap;
  try {
    bitmap = await createImageBitmap(file);
  } catch {
    throw new StickerError("unsupported_image");
  }
  const still = await stickerImage(square(bitmap, bitmap.width, bitmap.height));
  if (sniff(bytes) === "gif" && animatedGif(bytes)) {
    // Animated GIFs keep their frames as they are (shown contained in the square); the first
    // frame, already square, is the still for reduced motion.
    if (bytes.length > MAX_PART_BYTES) throw new StickerError("sticker_too_large");
    bitmap.close();
    return { main: { blob: new Blob([bytes], { type: "image/gif" }), width: bitmap.width || STICKER_PX, height: bitmap.height || STICKER_PX }, format: "gif", still };
  }
  bitmap.close();
  return { main: still, format: still.blob.type === "image/webp" ? "webp" : "png" };
}

/** Lottie JSON of a TGS sticker (gzip), checked for the Telegram shape. */
export async function readTgs(bytes: Uint8Array<ArrayBuffer>): Promise<Record<string, unknown>> {
  if (sniff(bytes) !== "tgs") throw new StickerError("unsupported_sticker_type");
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
  const text = await new Response(stream).text();
  if (text.length > 4 * 1024 * 1024) throw new StickerError("sticker_too_large");
  const data = JSON.parse(text) as Record<string, unknown>;
  if (typeof data.w !== "number" || typeof data.h !== "number" || !Array.isArray(data.layers)) throw new StickerError("unsupported_sticker_type");
  return data;
}

/**
 * Whether this browser shows VP9 video with its alpha channel. Safari (every browser on iOS and
 * iPadOS) decodes WebM VP9 at best without alpha, so it gets the converted animation instead.
 */
export function playsVp9Alpha(): boolean {
  if (typeof navigator === "undefined" || typeof document === "undefined") return false;
  const ua = navigator.userAgent;
  const apple = /iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1);
  const safari = /AppleWebKit/.test(ua) && !/Chrome|Chromium|CriOS|Edg|Firefox|FxiOS|Android/.test(ua);
  if (apple || safari) return false;
  return document.createElement("video").canPlayType('video/webm; codecs="vp9"') !== "";
}

function loadVideo(blob: Blob) {
  const video = document.createElement("video");
  video.muted = true;
  video.playsInline = true;
  video.preload = "auto";
  const url = URL.createObjectURL(blob);
  video.src = url;
  return {
    video,
    ready: new Promise<void>((resolve, reject) => {
      video.onloadeddata = () => resolve();
      video.onerror = () => reject(new StickerError("video_unsupported"));
      setTimeout(() => reject(new StickerError("video_unsupported")), 8000);
    }),
    done: () => URL.revokeObjectURL(url),
  };
}
function seek(video: HTMLVideoElement, time: number) {
  return new Promise<void>((resolve) => {
    video.onseeked = () => resolve();
    video.currentTime = time;
  });
}
/** Whether a drawn frame kept its transparency (a decoder without alpha paints it opaque). */
function hasAlpha(c: HTMLCanvasElement) {
  const data = c.getContext("2d")!.getImageData(0, 0, c.width, c.height).data;
  for (let i = 3; i < data.length; i += 16) if (data[i] < 250) return true;
  return false;
}

/**
 * First frame (PNG, 512 px) and an animated PNG (256 px, 15 fps, at most 3 s) of a VP9 video
 * sticker. Needs a browser that decodes VP9 with alpha; elsewhere it throws `video_unsupported`
 * and the sticker keeps Telegram's thumbnail until another device converts it.
 */
export async function convertVideoSticker(blob: Blob): Promise<{ still: PreparedPart; anim: PreparedPart }> {
  if (!playsVp9Alpha()) throw new StickerError("video_unsupported");
  const { video, ready, done } = loadVideo(blob);
  try {
    await ready;
    const width = video.videoWidth || STICKER_PX;
    const height = video.videoHeight || STICKER_PX;
    await seek(video, 0);
    const first = square(video, width, height);
    if (!hasAlpha(first)) throw new StickerError("video_unsupported");
    const still = { blob: await toBlob(first, "image/png"), width: STICKER_PX, height: STICKER_PX };
    const duration = Math.min(Number.isFinite(video.duration) ? video.duration : 3, 3);
    for (const [px, fps] of [[256, 15], [192, 10], [160, 8]] as const) {
      const frames: ImageData[] = [];
      for (let t = 0; t < duration - 0.001; t += 1 / fps) {
        await seek(video, t);
        frames.push(square(video, width, height, px).getContext("2d")!.getImageData(0, 0, px, px));
      }
      const anim = await encodeApng(frames, Math.round(1000 / fps));
      if (anim.size <= MAX_PART_BYTES) return { still, anim: { blob: anim, width: px, height: px } };
    }
    throw new StickerError("sticker_too_large");
  } finally {
    done();
  }
}

// ---- APNG encoder (no dependency): RGBA frames, filter "sub", zlib via CompressionStream ----

const CRC = (() => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    table[n] = c >>> 0;
  }
  return table;
})();
function crc32(bytes: Uint8Array) {
  let c = 0xffffffff;
  for (const b of bytes) c = CRC[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
function chunk(type: string, data: Uint8Array) {
  const out = new Uint8Array(12 + data.length);
  const view = new DataView(out.buffer);
  view.setUint32(0, data.length);
  for (let i = 0; i < 4; i++) out[4 + i] = type.charCodeAt(i);
  out.set(data, 8);
  view.setUint32(8 + data.length, crc32(out.subarray(4, 8 + data.length)));
  return out;
}
function u32s(...values: number[]) {
  const out = new Uint8Array(values.length * 4);
  const view = new DataView(out.buffer);
  values.forEach((v, i) => view.setUint32(i * 4, v));
  return out;
}
async function zlib(raw: Uint8Array<ArrayBuffer>) {
  const stream = new Blob([raw]).stream().pipeThrough(new CompressionStream("deflate"));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}
function filtered(frame: ImageData) {
  const { width, height, data } = frame;
  const stride = width * 4;
  const out = new Uint8Array((stride + 1) * height);
  for (let y = 0; y < height; y++) {
    const row = y * (stride + 1);
    out[row] = 1; // Sub: each byte minus the same channel of the pixel to its left.
    for (let x = 0; x < stride; x++) {
      const v = data[y * stride + x];
      out[row + 1 + x] = (v - (x >= 4 ? data[y * stride + x - 4] : 0)) & 0xff;
    }
  }
  return out;
}

/** An animated PNG that loops forever; every frame is a full frame that replaces the last. */
export async function encodeApng(frames: ImageData[], delayMs: number): Promise<Blob> {
  if (!frames.length) throw new StickerError("convert_failed");
  const { width, height } = frames[0];
  const parts: BlobPart[] = [new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])];
  const ihdr = new Uint8Array(13);
  ihdr.set(u32s(width, height));
  ihdr.set([8, 6, 0, 0, 0], 8); // 8-bit RGBA
  parts.push(chunk("IHDR", ihdr), chunk("acTL", u32s(frames.length, 0)));
  let sequence = 0;
  for (const [index, frame] of frames.entries()) {
    const fctl = new Uint8Array(26);
    fctl.set(u32s(sequence++, width, height, 0, 0));
    new DataView(fctl.buffer).setUint16(20, delayMs);
    new DataView(fctl.buffer).setUint16(22, 1000);
    fctl.set([1, 0], 24); // dispose to background, replace (no blending)
    parts.push(chunk("fcTL", fctl));
    const data = await zlib(filtered(frame));
    if (index === 0) parts.push(chunk("IDAT", data));
    else {
      const fdat = new Uint8Array(4 + data.length);
      fdat.set(u32s(sequence++));
      fdat.set(data, 4);
      parts.push(chunk("fdAT", fdat));
    }
  }
  parts.push(chunk("IEND", new Uint8Array()));
  return new Blob(parts, { type: "image/apng" });
}
