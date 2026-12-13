import { CROP_MAX_ZOOM, type ViewportCrop } from "./crop-viewport";
import type { InkStroke } from "./drawing";
/**
 * Crop on the device before upload (docs/specs/profile-images.md "Crop before upload", owner
 * request of 5 Dec 2026): a profile picture is cut to a square, a background to the profile
 * header's wide shape, and only those pixels are prepared, checked and uploaded. Everything
 * outside the crop stays on this device and is discarded.
 *
 * A crop is the same `{x, y, zoom}` the backgrounds always used (`cropStyle`): the picture
 * covers a frame of `aspect`, zoomed by `zoom` (1…4) and shifted so the focus point `x`, `y`
 * (0…1 of the free travel) is at the same relative place. `cropRect` turns it into the pixel
 * rectangle of the picture the frame shows. Apple: `ProfileCrop` in SocialHubKit
 * (ProfileCrop.swift), the same formulas.
 */

/** The visible area of one shape: focus point (0…1 of the picture) and zoom (1…4) over "cover". */
export type CropPoint = { x: number; y: number; zoom: number };
export const CENTER: CropPoint = { x: 0.5, y: 0.5, zoom: 1 };
export const MAX_ZOOM = CROP_MAX_ZOOM;

/** The profile picture's crop: a square (the avatars show the circle inside it). */
export const PICTURE_ASPECT = 1;
/**
 * The background's crop: the phone profile's visible header (390 × 247: the screen's width, cut
 * by the 587 px circle; ProfileHeader.css and AppShell.css). Wider headers (desktop, iPad) show
 * the middle of it, as "cover".
 */
export const HEADER_ASPECT = 390 / 247;
/** The header's curved bottom edge inside that frame (CSS `ellipse(75.3% 118.8% at 50% -18.8%)`). */
export const HEADER_CURVE = { rx: 0.753, ry: 1.188, cx: 0.5, cy: -0.188 };

export type CropShape = "picture" | "header";
export const CROP_ASPECT: Record<CropShape, number> = { picture: PICTURE_ASPECT, header: HEADER_ASPECT };

const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));
export function cleanCrop(c: CropPoint): CropPoint {
  const round = (v: number) => Math.round(v * 1000) / 1000;
  return { x: round(clamp(c.x, 0, 1)), y: round(clamp(c.y, 0, 1)), zoom: round(clamp(c.zoom, 1, MAX_ZOOM)) };
}

export interface CropRect { x: number; y: number; width: number; height: number }

/** Centre a single detected face in the square, with room for its circular mask. */
export function cropAroundFace(width: number, height: number, box: { x0: number; y0: number; x1: number; y1: number }): CropPoint {
  const edge = Math.min(width, height);
  const boxSize = Math.max((box.x1 - box.x0) * width, (box.y1 - box.y0) * height);
  const zoom = clamp(edge / (2 * boxSize), 1, MAX_ZOOM);
  const side = edge / zoom;
  const position = (center: number, size: number) => size > side ? (center - side / 2) / (size - side) : 0.5;
  return cleanCrop({
    x: position((box.x0 + box.x1) * width / 2, width),
    y: position((box.y0 + box.y1) * height / 2, height),
    zoom,
  });
}

/**
 * The part of a `width`×`height` picture a frame of `aspect` shows at `point`: the largest
 * rectangle of that aspect ("cover"), divided by the zoom, placed at `x`, `y` of the remaining
 * room. Pixels, unrounded.
 */
export function cropRect(width: number, height: number, aspect: number, point: CropPoint): CropRect {
  const p = { x: clamp(point.x, 0, 1), y: clamp(point.y, 0, 1), zoom: clamp(point.zoom, 1, MAX_ZOOM) };
  const coverWidth = Math.min(width, height * aspect);
  const coverHeight = coverWidth / aspect;
  const w = coverWidth / p.zoom;
  const h = coverHeight / p.zoom;
  return { x: (width - w) * p.x, y: (height - h) * p.y, width: w, height: h };
}

export function profileViewport(width: number, height: number, aspect: number, point: CropPoint): ViewportCrop {
  const r = cropRect(width, height, aspect, point);
  return { x: r.x / width, y: r.y / height, width: r.width / width, height: r.height / height };
}

export function profileCropPoint(crop: ViewportCrop, previous: CropPoint): CropPoint {
  return {
    x: 1 - crop.width > 1e-8 ? clamp(crop.x / (1 - crop.width), 0, 1) : previous.x,
    y: 1 - crop.height > 1e-8 ? clamp(crop.y / (1 - crop.height), 0, 1) : previous.y,
    zoom: 1 / Math.max(crop.width, crop.height),
  };
}

/** True when the whole picture already is the crop (no cut needed): its aspect, centred, unzoomed. */
export function isWholePicture(width: number, height: number, aspect: number, point: CropPoint) {
  const r = cropRect(width, height, aspect, point);
  return r.width >= width - 1 && r.height >= height - 1;
}

/** Output size for a crop of `rect`, scaled so its long edge is at most `longEdge` (never upscaled). */
export function croppedSize(rect: CropRect, longEdge: number) {
  const scale = Math.min(1, longEdge / Math.max(rect.width, rect.height));
  return { width: Math.max(1, Math.round(rect.width * scale)), height: Math.max(1, Math.round(rect.height * scale)) };
}

/**
 * Where the picture sits in an editor frame of `frame` size (px) for `point`: its drawn size and
 * offset (relative to the frame's top-left). Moving by `dx` px changes `x` by `-dx / travel.x`.
 */
export function cropLayout(natural: { width: number; height: number }, frame: { width: number; height: number }, point: CropPoint) {
  const r = cropRect(natural.width, natural.height, frame.width / frame.height, point);
  const scale = frame.width / r.width;
  return {
    width: natural.width * scale,
    height: natural.height * scale,
    left: -r.x * scale,
    top: -r.y * scale,
    travel: { x: (natural.width - r.width) * scale, y: (natural.height - r.height) * scale },
  };
}

/** Translate drawing coordinates between the oriented photo and its crop. */
export function cropInk(strokes: InkStroke[], width: number, height: number, rect: CropRect, inverse = false): InkStroke[] {
  const scale = Math.min(width, height) / Math.min(rect.width, rect.height);
  return strokes.map((stroke) => ({
    ...stroke, width: stroke.width * (inverse ? 1 / scale : scale),
    points: stroke.points.map(({ x, y }) => inverse
      ? { x: (rect.x + x * rect.width) / width, y: (rect.y + y * rect.height) / height }
      : { x: (x * width - rect.x) / rect.width, y: (y * height - rect.y) / rect.height }),
  }));
}
