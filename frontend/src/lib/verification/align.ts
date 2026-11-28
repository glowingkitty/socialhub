/**
 * Face alignment for the face match: the similarity transform (scale, rotation, shift) that
 * maps the five landmarks onto the 112×112 template the SFace model was trained with (the
 * ArcFace template, also used by OpenCV's `FaceRecognizerSF.alignCrop`). Least squares
 * (Umeyama without reflection). Apple: `SocialHubKit/Verification.swift`, same numbers.
 */
import type { FivePoints, Point } from "./pose";

export const ALIGN_SIZE = 112;
export const TEMPLATE: FivePoints = [
  { x: 38.2946, y: 51.6963 },
  { x: 73.5318, y: 51.5014 },
  { x: 56.0252, y: 71.7366 },
  { x: 41.5493, y: 92.3655 },
  { x: 70.7299, y: 92.2041 },
];

/** `[a, b, c, d, e, f]` as in canvas `setTransform`: x' = a·x + c·y + e, y' = b·x + d·y + f. */
export type Affine = [number, number, number, number, number, number];

/** The transform taking image points `from` onto `to` (default: the template). */
export function similarityTransform(from: readonly Point[], to: readonly Point[] = TEMPLATE): Affine {
  const n = from.length;
  let fx = 0, fy = 0, tx = 0, ty = 0;
  for (let i = 0; i < n; i++) { fx += from[i].x; fy += from[i].y; tx += to[i].x; ty += to[i].y; }
  fx /= n; fy /= n; tx /= n; ty /= n;
  // a = Σ(u·x' + v·y'), b = Σ(u·y' − v·x'), with u,v the centred source and x',y' the centred target.
  let a = 0, b = 0, norm = 0;
  for (let i = 0; i < n; i++) {
    const u = from[i].x - fx, v = from[i].y - fy;
    const x = to[i].x - tx, y = to[i].y - ty;
    a += u * x + v * y;
    b += u * y - v * x;
    norm += u * u + v * v;
  }
  if (norm === 0) throw new Error("degenerate_landmarks");
  const sc = a / norm, ss = b / norm; // s·cos θ, s·sin θ
  return [sc, ss, -ss, sc, tx - (sc * fx - ss * fy), ty - (ss * fx + sc * fy)];
}

export function apply(m: Affine, p: Point): Point {
  return { x: m[0] * p.x + m[2] * p.y + m[4], y: m[1] * p.x + m[3] * p.y + m[5] };
}

/**
 * Draw the aligned 112×112 face of `source` (video frame, bitmap or image) and return its RGB
 * pixels as planar float32 in the model's layout (1×3×112×112, RGB, values 0–255: OpenCV's
 * `FaceRecognizerSF` feeds `blobFromImage(bgr, swapRB = true)`, i.e. RGB, without scaling).
 */
export function alignedPixels(source: CanvasImageSource, landmarks: FivePoints): Float32Array {
  const canvas = new OffscreenCanvas(ALIGN_SIZE, ALIGN_SIZE);
  const ctx = canvas.getContext("2d", { willReadFrequently: true })!;
  const m = similarityTransform(landmarks);
  ctx.setTransform(m[0], m[1], m[2], m[3], m[4], m[5]);
  ctx.drawImage(source, 0, 0);
  const rgba = ctx.getImageData(0, 0, ALIGN_SIZE, ALIGN_SIZE).data;
  return planarRGB(rgba);
}

/** RGBA bytes → planar RGB float32 (the blob layout SFace receives in OpenCV). */
export function planarRGB(rgba: Uint8ClampedArray | Uint8Array): Float32Array {
  const plane = ALIGN_SIZE * ALIGN_SIZE;
  const out = new Float32Array(3 * plane);
  for (let i = 0; i < plane; i++) {
    out[i] = rgba[i * 4];
    out[plane + i] = rgba[i * 4 + 1];
    out[2 * plane + i] = rgba[i * 4 + 2];
  }
  return out;
}
