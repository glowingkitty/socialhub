import type { InkStroke } from "./drawing";
import type { PlainKey } from "./moderation-copy";
/**
 * Photo edits on this device, before a post's media pipeline (docs: composer media preview).
 *
 * Pure math only, so it is unit-testable without a browser canvas:
 * - geometry: quarter turns, a straighten angle (±45°) and a crop rectangle in the turned frame,
 *   combined into one affine matrix from source pixels to output pixels;
 * - colour: brightness, contrast, saturation and warmth, then one preset filter mixed in by
 *   strength, as per-pixel functions on RGBA bytes.
 * `photo-edit-canvas.ts` draws with these on a 2D canvas.
 */

export type AspectPreset = "free" | "square" | "4:5" | "16:9";
export type FilterId = "vivid" | "warm" | "cool" | "faded" | "mono" | "vintage";

/** A crop in the turned frame, as shares of its width and height (0…1). */
export interface CropRect { x: number; y: number; width: number; height: number }

export interface PhotoEdit {
  /** Ink in the oriented source image coordinates. */
  strokes?: InkStroke[];
  aspect: AspectPreset;
  crop: CropRect;
  /** Clockwise quarter turns. */
  turns: 0 | 1 | 2 | 3;
  /** Straighten, in degrees (clockwise positive), within ±STRAIGHTEN_LIMIT. */
  straighten: number;
  /** −1…1 each; 0 leaves the photo as it is. */
  brightness: number;
  contrast: number;
  saturation: number;
  warmth: number;
  filter: FilterId | null;
  /** 0…1: how much of the filter is mixed in. */
  filterStrength: number;
}

export const STRAIGHTEN_LIMIT = 45;
export const FULL_CROP: CropRect = { x: 0, y: 0, width: 1, height: 1 };
export const ORIGINAL_EDIT: PhotoEdit = {
  aspect: "free", crop: FULL_CROP, turns: 0, straighten: 0,
  brightness: 0, contrast: 0, saturation: 0, warmth: 0, filter: null, filterStrength: 1,
};

/** `label`: a message key; render it with `t(label)`. */
export const ASPECTS: readonly { id: AspectPreset; label: PlainKey; ratio: number | null }[] = [
  { id: "free", label: "composer.photoAspectFree", ratio: null },
  { id: "square", label: "composer.photoAspectSquare", ratio: 1 },
  { id: "4:5", label: "composer.photoAspect45", ratio: 4 / 5 },
  { id: "16:9", label: "composer.photoAspect169", ratio: 16 / 9 },
];

export const FILTERS: readonly { id: FilterId; label: PlainKey }[] = [
  { id: "vivid", label: "composer.photoFilterVivid" },
  { id: "warm", label: "composer.photoFilterWarm" },
  { id: "cool", label: "composer.photoFilterCool" },
  { id: "faded", label: "composer.photoFilterFaded" },
  { id: "mono", label: "composer.photoFilterMono" },
  { id: "vintage", label: "composer.photoFilterVintage" },
];

export const ADJUSTMENTS = [
  { id: "brightness", label: "composer.photoBrightness" },
  { id: "contrast", label: "composer.photoContrast" },
  { id: "saturation", label: "composer.photoSaturation" },
  { id: "warmth", label: "composer.photoWarmth" },
] as const;

const clamp = (value: number, min: number, max: number) => Math.min(max, Math.max(min, value));
const EPSILON = 1e-6;

export function aspectRatio(aspect: AspectPreset): number | null {
  return ASPECTS.find(({ id }) => id === aspect)?.ratio ?? null;
}

/** The photo's size after `turns` clockwise quarter turns. */
export function frameSize(width: number, height: number, turns: number) {
  return turns % 2 ? { width: height, height: width } : { width, height };
}

/**
 * How much a photo turned by `degrees` must grow to still cover its own frame (no empty corners).
 */
export function coverScale(width: number, height: number, degrees: number) {
  const angle = Math.abs(degrees) * Math.PI / 180;
  const cos = Math.cos(angle), sin = Math.sin(angle);
  return Math.max((width * cos + height * sin) / width, (width * sin + height * cos) / height);
}

/** The largest centred crop of `aspect` in a frame of this size (Free: the whole frame). */
export function presetCrop(aspect: AspectPreset, frameWidth: number, frameHeight: number): CropRect {
  const ratio = aspectRatio(aspect);
  if (!ratio) return { ...FULL_CROP };
  if (frameHeight * ratio <= frameWidth) {
    const width = frameHeight * ratio / frameWidth;
    return { x: (1 - width) / 2, y: 0, width, height: 1 };
  }
  const height = frameWidth / ratio / frameHeight;
  return { x: 0, y: (1 - height) / 2, width: 1, height };
}

/** Keep a crop inside the frame and at least `min` of it (shares). */
export function clampCrop(crop: CropRect, min = 0.05): CropRect {
  const width = clamp(crop.width, min, 1);
  const height = clamp(crop.height, min, 1);
  return { x: clamp(crop.x, 0, 1 - width), y: clamp(crop.y, 0, 1 - height), width, height };
}

/** Move a crop by shares of the frame, stopping at the frame's edges. */
export function moveCrop(crop: CropRect, dx: number, dy: number): CropRect {
  return clampCrop({ ...crop, x: crop.x + dx, y: crop.y + dy });
}

export type Corner = "nw" | "ne" | "sw" | "se";

/**
 * Drag one corner of a crop by shares of the frame; the opposite corner stays. With a preset the
 * crop keeps its aspect (`ratio` is width / height in pixels of a frame `frameWidth × frameHeight`).
 */
export function resizeCrop(crop: CropRect, corner: Corner, dx: number, dy: number,
  frame: { width: number; height: number }, ratio: number | null, min = 0.08): CropRect {
  const west = corner === "nw" || corner === "sw";
  const north = corner === "nw" || corner === "ne";
  const anchorX = west ? crop.x + crop.width : crop.x;
  const anchorY = north ? crop.y + crop.height : crop.y;
  const room = { x: west ? anchorX : 1 - anchorX, y: north ? anchorY : 1 - anchorY };
  let width = clamp(crop.width + (west ? -dx : dx), min, room.x);
  let height = clamp(crop.height + (north ? -dy : dy), min, room.y);
  if (ratio) {
    // Shares: height share = width share · frameWidth / (ratio · frameHeight).
    const factor = frame.width / (ratio * frame.height);
    // Follow whichever side moved more; then fit inside the room the anchor leaves.
    if (Math.abs(dx) * frame.width >= Math.abs(dy) * frame.height) height = width * factor;
    else width = height / factor;
    const fit = Math.min(1, room.x / width, room.y / height);
    width *= fit;
    height *= fit;
    // Too small to keep its aspect here: the crop stays as it was.
    if (width < min - EPSILON || height < min - EPSILON) return crop;
  }
  return {
    x: west ? anchorX - width : anchorX,
    y: north ? anchorY - height : anchorY,
    width,
    height,
  };
}

/** A 2D affine matrix in canvas order: x' = a·x + c·y + e, y' = b·x + d·y + f. */
export type Matrix = [a: number, b: number, c: number, d: number, e: number, f: number];

export function multiply([a1, b1, c1, d1, e1, f1]: Matrix, [a2, b2, c2, d2, e2, f2]: Matrix): Matrix {
  return [
    a1 * a2 + c1 * b2, b1 * a2 + d1 * b2,
    a1 * c2 + c1 * d2, b1 * c2 + d1 * d2,
    a1 * e2 + c1 * f2 + e1, b1 * e2 + d1 * f2 + f1,
  ];
}
const translate = (x: number, y: number): Matrix => [1, 0, 0, 1, x, y];
const scale = (s: number): Matrix => [s, 0, 0, s, 0, 0];
const rotate = (degrees: number): Matrix => {
  const angle = degrees * Math.PI / 180;
  const cos = Math.cos(angle), sin = Math.sin(angle);
  return [cos, sin, -sin, cos, 0, 0];
};

export function applyMatrix([a, b, c, d, e, f]: Matrix, x: number, y: number) {
  return { x: a * x + c * y + e, y: b * x + d * y + f };
}

/**
 * Source pixels → the turned, straightened frame (same size as the turned photo; a straightened
 * photo is enlarged just enough to cover it).
 */
export function frameMatrix(edit: Pick<PhotoEdit, "turns" | "straighten">, width: number, height: number): Matrix {
  const frame = frameSize(width, height, edit.turns);
  const grow = coverScale(frame.width, frame.height, edit.straighten);
  return [
    translate(frame.width / 2, frame.height / 2),
    rotate(edit.straighten),
    scale(grow),
    rotate(edit.turns * 90),
    translate(-width / 2, -height / 2),
  ].reduce(multiply);
}

/**
 * The output of an edit: its size (the crop at the source's resolution, at most `maxEdge` long)
 * and the matrix that draws the source into it.
 */
export function editGeometry(edit: PhotoEdit, width: number, height: number, maxEdge = Infinity) {
  const frame = frameSize(width, height, edit.turns);
  const crop = clampCrop(edit.crop, 0);
  const cropWidth = crop.width * frame.width;
  const cropHeight = crop.height * frame.height;
  const fit = Math.min(1, maxEdge / Math.max(cropWidth, cropHeight));
  const outWidth = Math.max(1, Math.round(cropWidth * fit));
  const outHeight = Math.max(1, Math.round(cropHeight * fit));
  const matrix = multiply(
    multiply([outWidth / cropWidth, 0, 0, outHeight / cropHeight, 0, 0], translate(-crop.x * frame.width, -crop.y * frame.height)),
    frameMatrix(edit, width, height),
  );
  return { width: outWidth, height: outHeight, matrix, frame };
}

/** Whether the edit changes the photo's shape (crop, turns or straighten). */
export function changesGeometry(edit: PhotoEdit) {
  const { crop } = edit;
  return edit.turns !== 0 || Math.abs(edit.straighten) > EPSILON ||
    crop.x > EPSILON || crop.y > EPSILON || crop.width < 1 - EPSILON || crop.height < 1 - EPSILON;
}

/** Whether the edit changes any pixel colour. */
export function changesColour(edit: PhotoEdit) {
  return [edit.brightness, edit.contrast, edit.saturation, edit.warmth].some((value) => Math.abs(value) > EPSILON) ||
    (!!edit.filter && edit.filterStrength > EPSILON);
}

export function isOriginal(edit: PhotoEdit | null | undefined) {
  return !edit || (!changesGeometry(edit) && !changesColour(edit) && !edit.strokes?.length);
}

/** After a quarter turn the frame changes shape: keep the preset, start Free on the whole frame. */
export function turnClockwise(edit: PhotoEdit, width: number, height: number): PhotoEdit {
  const turns = ((edit.turns + 1) % 4) as PhotoEdit["turns"];
  const frame = frameSize(width, height, turns);
  return { ...edit, turns, crop: presetCrop(edit.aspect, frame.width, frame.height) };
}

export function withAspect(edit: PhotoEdit, aspect: AspectPreset, width: number, height: number): PhotoEdit {
  const frame = frameSize(width, height, edit.turns);
  return { ...edit, aspect, crop: presetCrop(aspect, frame.width, frame.height) };
}

type Rgb = [number, number, number];
const luma = (r: number, g: number, b: number) => 0.2126 * r + 0.7152 * g + 0.0722 * b;

function saturate([r, g, b]: Rgb, amount: number): Rgb {
  const l = luma(r, g, b);
  return [l + (r - l) * amount, l + (g - l) * amount, l + (b - l) * amount];
}
const contrast = ([r, g, b]: Rgb, factor: number): Rgb => [(r - 128) * factor + 128, (g - 128) * factor + 128, (b - 128) * factor + 128];

/** Each filter at full strength. */
const FILTER_FUNCTIONS: Record<FilterId, (rgb: Rgb) => Rgb> = {
  vivid: (rgb) => contrast(saturate(rgb, 1.45), 1.12),
  warm: ([r, g, b]) => saturate([r + 22, g + 6, b - 22], 1.08),
  cool: ([r, g, b]) => [r - 18, g + 2, b + 24],
  faded: (rgb) => {
    const [r, g, b] = saturate(rgb, 0.65);
    return [36 + r * 0.8, 36 + g * 0.8, 40 + b * 0.78];
  },
  mono: ([r, g, b]) => {
    const l = (luma(r, g, b) - 128) * 1.08 + 128;
    return [l, l, l];
  },
  vintage: ([r, g, b]) => [
    0.393 * r + 0.769 * g + 0.189 * b,
    0.349 * r + 0.686 * g + 0.168 * b,
    0.272 * r + 0.534 * g + 0.131 * b,
  ],
};

/** One pixel through the edit's adjustments, then its filter mixed in by strength (0…255 out). */
export function editPixel(r: number, g: number, b: number, edit: Pick<PhotoEdit, "brightness" | "contrast" | "saturation" | "warmth" | "filter" | "filterStrength">): Rgb {
  let rgb: Rgb = [r, g, b];
  if (edit.brightness) {
    const shift = edit.brightness * 100;
    rgb = [rgb[0] + shift, rgb[1] + shift, rgb[2] + shift];
  }
  if (edit.contrast) rgb = contrast(rgb, 1 + edit.contrast * (edit.contrast > 0 ? 1 : 0.8));
  if (edit.saturation) rgb = saturate(rgb, 1 + edit.saturation);
  if (edit.warmth) rgb = [rgb[0] + edit.warmth * 40, rgb[1] + edit.warmth * 8, rgb[2] - edit.warmth * 40];
  rgb = [clamp(rgb[0], 0, 255), clamp(rgb[1], 0, 255), clamp(rgb[2], 0, 255)];
  if (edit.filter && edit.filterStrength > 0) {
    const strength = clamp(edit.filterStrength, 0, 1);
    const filtered = FILTER_FUNCTIONS[edit.filter](rgb);
    rgb = [
      rgb[0] + (clamp(filtered[0], 0, 255) - rgb[0]) * strength,
      rgb[1] + (clamp(filtered[1], 0, 255) - rgb[1]) * strength,
      rgb[2] + (clamp(filtered[2], 0, 255) - rgb[2]) * strength,
    ];
  }
  return [Math.round(rgb[0]), Math.round(rgb[1]), Math.round(rgb[2])];
}

/** Colour edits on RGBA bytes, in place; alpha stays. */
export function editPixels(data: Uint8ClampedArray, edit: PhotoEdit) {
  if (!changesColour(edit)) return data;
  for (let i = 0; i < data.length; i += 4) {
    const [r, g, b] = editPixel(data[i], data[i + 1], data[i + 2], edit);
    data[i] = r;
    data[i + 1] = g;
    data[i + 2] = b;
  }
  return data;
}
