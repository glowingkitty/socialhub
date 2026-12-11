/**
 * Draws photo edits (photo-edit.ts) on a 2D canvas, on this device only. The edited photo is a
 * lossless PNG at the crop's own resolution (at most the full post size); the post pipeline
 * (demo-post-media.ts) then makes its three sizes from it, drops metadata and encodes it with
 * its usual type and quality.
 */
import { editGeometry, editPixels, type PhotoEdit } from "./photo-edit";
import { drawingOf, paintInk, withDrawing, type InkStroke } from "./drawing";
import { PHOTO_FULL_EDGE } from "./post-media-limits";
import { t } from "./i18n";

export interface OpenPhoto {
  source: CanvasImageSource;
  width: number;
  height: number;
  dispose: () => void;
}

/** Decode a photo with its orientation applied. */
export async function openPhoto(blob: Blob, fallback?: { width: number; height: number }): Promise<OpenPhoto> {
  try {
    const bitmap = await createImageBitmap(blob, { imageOrientation: "from-image" });
    return { source: bitmap, width: bitmap.width, height: bitmap.height, dispose: () => bitmap.close() };
  } catch {
    const image = new Image();
    const url = URL.createObjectURL(blob);
    try {
      image.src = url;
      await image.decode();
    } catch {
      URL.revokeObjectURL(url);
      throw new Error(t("composer.photoUnreadable"));
    }
    return {
      source: image,
      width: image.naturalWidth || fallback?.width || 1,
      height: image.naturalHeight || fallback?.height || 1,
      dispose: () => URL.revokeObjectURL(url),
    };
  }
}

/** A smaller copy for live previews (the edit's shares and angles do not depend on size). */
export function downscale(photo: OpenPhoto, maxEdge: number): OpenPhoto {
  const fit = Math.min(1, maxEdge / Math.max(photo.width, photo.height));
  if (fit === 1) return { ...photo, dispose: () => {} };
  const canvas = Object.assign(document.createElement("canvas"), {
    width: Math.max(1, Math.round(photo.width * fit)),
    height: Math.max(1, Math.round(photo.height * fit)),
  });
  const context = canvas.getContext("2d");
  if (!context) throw new Error("Photo editing isn’t available here.");
  context.imageSmoothingQuality = "high";
  context.drawImage(photo.source, 0, 0, canvas.width, canvas.height);
  return { source: canvas, width: canvas.width, height: canvas.height, dispose: () => {} };
}

/** Convert source-normalized ink to the cropped frame, or invert that conversion. */
export function projectInk(strokes: InkStroke[], source: { width: number; height: number }, edit: PhotoEdit, maxEdge: number, inverse = false) {
  const { width, height, matrix } = editGeometry(edit, source.width, source.height, maxEdge);
  const transform = new DOMMatrix(matrix);
  const sourceSize = { width: source.width, height: source.height };
  const outputSize = { width, height };
  const [from, to] = inverse ? [outputSize, sourceSize] : [sourceSize, outputSize];
  const mapping = inverse ? transform.inverse() : transform;
  const weight = Math.hypot(mapping.a, mapping.b) * Math.min(from.width, from.height) / Math.min(to.width, to.height);
  return strokes.map(({ color, width: lineWidth, points }) => ({
    color, width: lineWidth * weight, points: points.map(({ x, y }) => {
      const point = mapping.transformPoint({ x: x * from.width, y: y * from.height });
      return { x: point.x / to.width, y: point.y / to.height };
    }),
  }));
}

/** Draw `edit` of `photo` into `canvas` (resized to the result), at most `maxEdge` long. */
export function drawEdit(canvas: HTMLCanvasElement, photo: OpenPhoto, edit: PhotoEdit, maxEdge = PHOTO_FULL_EDGE) {
  const { width, height, matrix } = editGeometry(edit, photo.width, photo.height, maxEdge);
  canvas.width = width;
  canvas.height = height;
  const context = canvas.getContext("2d", { willReadFrequently: true });
  if (!context) throw new Error("Photo editing isn’t available here.");
  context.setTransform(1, 0, 0, 1, 0, 0);
  context.clearRect(0, 0, width, height);
  context.imageSmoothingEnabled = true;
  context.imageSmoothingQuality = "high";
  context.setTransform(...matrix);
  context.drawImage(photo.source, 0, 0, photo.width, photo.height);
  context.setTransform(1, 0, 0, 1, 0, 0);
  const pixels = context.getImageData(0, 0, width, height);
  editPixels(pixels.data, edit);
  context.putImageData(pixels, 0, 0);
  if (edit.strokes?.length) paintInk(context, projectInk(edit.strokes, photo, edit, maxEdge), width, height);
  return canvas;
}

/** The edited photo as a new file for the post pipeline. */
export async function exportEdit(original: Blob, edit: PhotoEdit, fallback?: { width: number; height: number }): Promise<File> {
  const photo = await openPhoto(original, fallback);
  try {
    const canvas = drawEdit(document.createElement("canvas"), photo, edit);
    const blob = await new Promise<Blob>((resolve, reject) => {
      canvas.toBlob((result) => result ? resolve(result) : reject(new Error(t("composer.photoSaveFailed"))), "image/png");
    });
    const strokes = [...(drawingOf(original)?.strokes ?? []), ...(edit.strokes ?? [])];
    return withDrawing(new File([blob], original instanceof File ? original.name.replace(/\.[^.]+$/, "") + ".png" : "edited.png", { type: "image/png" }), projectInk(strokes, photo, edit, PHOTO_FULL_EDGE));
  } finally {
    photo.dispose();
  }
}
