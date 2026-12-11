import { test, expect } from '@playwright/test';
import { CENTER, cleanCrop, cropAroundFace, cropLayout, cropRect, croppedSize, HEADER_ASPECT, isWholePicture, PICTURE_ASPECT } from '../../src/lib/profile-crop';

// docs/specs/profile-images.md "Crop before upload": the same formulas are checked by the Apple
// kit (ProfileCropTests.swift).

const round = (r: { x: number; y: number; width: number; height: number }) =>
  ({ x: Math.round(r.x), y: Math.round(r.y), width: Math.round(r.width), height: Math.round(r.height) });

test('a picture crop is the centred square at zoom 1, smaller and moved with zoom and focus', () => {
  // A 3:2 landscape: the largest square, centred.
  expect(round(cropRect(2400, 1600, PICTURE_ASPECT, CENTER))).toEqual({ x: 400, y: 0, width: 1600, height: 1600 });
  // Zoom 2 at the right edge, vertically centred.
  expect(round(cropRect(2400, 1600, PICTURE_ASPECT, { x: 1, y: 0.5, zoom: 2 }))).toEqual({ x: 1600, y: 400, width: 800, height: 800 });
  // A portrait at the top.
  expect(round(cropRect(1000, 1500, PICTURE_ASPECT, { x: 0.5, y: 0, zoom: 1 }))).toEqual({ x: 0, y: 0, width: 1000, height: 1000 });
});

test('a background crop has the header aspect (390 × 247)', () => {
  expect(HEADER_ASPECT).toBeCloseTo(390 / 247, 6);
  // Wider than the header: the full height; a 3:2 picture: the full width (2400 × 1520) at zoom 1.
  const wide = cropRect(4000, 1000, HEADER_ASPECT, CENTER);
  expect(wide.height).toBeCloseTo(1000, 6);
  expect(wide.width / wide.height).toBeCloseTo(HEADER_ASPECT, 6);
  const zoomed = cropRect(2400, 1600, HEADER_ASPECT, { x: 0.5, y: 0, zoom: 1.5 });
  expect(round(zoomed)).toEqual({ x: 400, y: 0, width: 1600, height: 1013 });
});

test('crops are clamped: focus 0…1, zoom 1…4', () => {
  expect(cleanCrop({ x: -1, y: 2, zoom: 9 })).toEqual({ x: 0, y: 1, zoom: 4 });
  expect(cleanCrop({ x: 0.12345, y: 0.5, zoom: 0.5 })).toEqual({ x: 0.123, y: 0.5, zoom: 1 });
});

test('the whole picture needs no cut only when it already has the aspect and is not zoomed', () => {
  expect(isWholePicture(1000, 1000, PICTURE_ASPECT, CENTER)).toBe(true);
  expect(isWholePicture(1000, 1000, PICTURE_ASPECT, { ...CENTER, zoom: 1.2 })).toBe(false);
  expect(isWholePicture(1200, 1000, PICTURE_ASPECT, CENTER)).toBe(false);
  expect(isWholePicture(2048, 1297, HEADER_ASPECT, CENTER)).toBe(true);
});

test('output sizes: long edge at most the limit, never upscaled', () => {
  expect(croppedSize({ x: 0, y: 0, width: 3200, height: 2026 }, 2048)).toEqual({ width: 2048, height: 1297 });
  expect(croppedSize({ x: 0, y: 0, width: 800, height: 800 }, 2048)).toEqual({ width: 800, height: 800 });
});

test('the editor layout shows exactly the crop in the frame and travels across the rest', () => {
  const natural = { width: 2400, height: 1600 };
  const frame = { width: 300, height: 300 };
  const point = { x: 1, y: 0.5, zoom: 2 };
  const layout = cropLayout(natural, frame, point);
  const rect = cropRect(natural.width, natural.height, 1, point);
  const scale = frame.width / rect.width;
  // The crop's top-left lands on the frame's top-left, its size fills the frame.
  expect(layout.left + rect.x * scale).toBeCloseTo(0, 6);
  expect(layout.top + rect.y * scale).toBeCloseTo(0, 6);
  expect(rect.width * scale).toBeCloseTo(300, 6);
  expect(layout.width).toBeCloseTo(900, 6);
  expect(layout.travel).toEqual({ x: 600, y: 300 });
});

test('the normalized face bounds determine the crop for both avatar shapes', () => {
  const box = { x0: 0.75, y0: 0.43, x1: 0.85, y1: 0.67 };
  const rect = cropRect(2000, 1000, PICTURE_ASPECT, cropAroundFace(2000, 1000, box));
  expect(Math.abs(rect.width - 480)).toBeLessThan(0.1);
  expect(Math.abs(rect.x + rect.width / 2 - 1600)).toBeLessThan(1);
  expect(Math.abs(rect.y + rect.height / 2 - 550)).toBeLessThan(1);
});
