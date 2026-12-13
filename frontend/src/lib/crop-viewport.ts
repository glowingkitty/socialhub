/** The portion of the source under the fixed frame, in source fractions. */
export interface ViewportCrop { x: number; y: number; width: number; height: number }
export interface ViewportPoint { x: number; y: number }

export const CROP_MAX_ZOOM = 4;
const clamp = (value: number, min: number, max: number) => Math.min(max, Math.max(min, value));

export function transformCrop(crop: ViewportCrop, previous: ViewportPoint, next: ViewportPoint, scale: number) {
  const maxExtent = Math.max(crop.width, crop.height);
  // Grandfather saved crops that are tighter than the interactive zoom limit.
  const extent = clamp(maxExtent / scale, Math.min(maxExtent, 1 / CROP_MAX_ZOOM), 1);
  const width = crop.width * extent / maxExtent;
  const height = crop.height * extent / maxExtent;
  const x = crop.x + previous.x * crop.width - next.x * width;
  const y = crop.y + previous.y * crop.height - next.y * height;
  const bounded = { x: clamp(x, 0, 1 - width), y: clamp(y, 0, 1 - height), width, height };

  // A small inward stretch gives at the edges without uncovering any of the frame.
  // The committed crop stays on the boundary and responds immediately on reversal.
  const overflow = Math.max(Math.abs(x - bounded.x) / width, Math.abs(y - bounded.y) / height,
    Math.abs(maxExtent / scale - extent) / extent);
  const stretch = 0.055 * overflow / (0.12 + overflow);
  const visual = {
    x: bounded.x + clamp(next.x, 0, 1) * width * stretch,
    y: bounded.y + clamp(next.y, 0, 1) * height * stretch,
    width: width * (1 - stretch), height: height * (1 - stretch),
  };
  return { crop: bounded, visual, stretched: stretch > 1e-6 };
}
