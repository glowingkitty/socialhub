import { expect, test } from '@playwright/test';
import {
  ORIGINAL_EDIT, applyMatrix, changesColour, changesGeometry, clampCrop, coverScale, editGeometry, editPixel, editPixels,
  frameMatrix, isOriginal, moveCrop, presetCrop, resizeCrop, turnClockwise, withAspect, type PhotoEdit,
} from '../../src/lib/photo-edit';

const near = (value: number, expected: number, digits = 6) => expect(value).toBeCloseTo(expected, digits);

test('presets give the largest centred crop of their aspect; Free keeps the whole frame', () => {
  expect(presetCrop('free', 1600, 900)).toEqual({ x: 0, y: 0, width: 1, height: 1 });
  for (const [aspect, ratio] of [['square', 1], ['4:5', 0.8], ['16:9', 16 / 9]] as const) {
    for (const [width, height] of [[1600, 900], [900, 1600], [1000, 1000]]) {
      const crop = presetCrop(aspect, width, height);
      near((crop.width * width) / (crop.height * height), ratio);
      expect(Math.max(crop.width, crop.height)).toBeCloseTo(1, 6);
      near(crop.x + crop.width / 2, 0.5);
      near(crop.y + crop.height / 2, 0.5);
    }
  }
});

test('the output of a crop has the preset aspect at the source resolution, capped at the full size', () => {
  for (const [aspect, ratio] of [['square', 1], ['4:5', 0.8], ['16:9', 16 / 9]] as const) {
    const edit = withAspect(ORIGINAL_EDIT, aspect, 4000, 3000);
    const out = editGeometry(edit, 4000, 3000, 2560);
    expect(Math.abs(out.width / out.height - ratio)).toBeLessThan(0.002);
    expect(Math.max(out.width, out.height)).toBe(2560);
  }
  const small = editGeometry(withAspect(ORIGINAL_EDIT, 'square', 800, 600), 800, 600, 2560);
  expect(small).toMatchObject({ width: 600, height: 600 });
  expect(editGeometry(ORIGINAL_EDIT, 800, 600, 2560)).toMatchObject({ width: 800, height: 600 });
});

test('a quarter turn swaps the frame and maps the corners clockwise', () => {
  const turned = turnClockwise(ORIGINAL_EDIT, 400, 300);
  expect(turned.turns).toBe(1);
  const out = editGeometry(turned, 400, 300);
  expect(out).toMatchObject({ width: 300, height: 400 });
  // Clockwise: the source's top-left lands top-right, its bottom-left lands top-left.
  const topLeft = applyMatrix(out.matrix, 0, 0);
  near(topLeft.x, 300); near(topLeft.y, 0);
  const bottomLeft = applyMatrix(out.matrix, 0, 300);
  near(bottomLeft.x, 0); near(bottomLeft.y, 0);
  // Four turns are the original again; a preset is kept across turns.
  let edit: PhotoEdit = withAspect(ORIGINAL_EDIT, '16:9', 400, 300);
  for (let i = 0; i < 4; i++) edit = turnClockwise(edit, 400, 300);
  expect(edit.turns).toBe(0);
  expect(edit.aspect).toBe('16:9');
  const once = turnClockwise(withAspect(ORIGINAL_EDIT, '16:9', 400, 300), 400, 300);
  const geometry = editGeometry(once, 400, 300);
  expect(Math.abs(geometry.width / geometry.height - 16 / 9)).toBeLessThan(0.01);
});

test('straightening enlarges the photo just enough to cover its frame', () => {
  expect(coverScale(400, 300, 0)).toBe(1);
  for (const degrees of [-45, -12.5, 7, 30, 45]) {
    const matrix = frameMatrix({ turns: 0, straighten: degrees }, 400, 300);
    // Every frame corner maps back inside the source photo.
    const [a, b, c, d, e, f] = matrix;
    const det = a * d - b * c;
    for (const [x, y] of [[0, 0], [400, 0], [0, 300], [400, 300]]) {
      const sx = (d * (x - e) - c * (y - f)) / det;
      const sy = (-b * (x - e) + a * (y - f)) / det;
      expect(sx).toBeGreaterThanOrEqual(-1e-6); expect(sx).toBeLessThanOrEqual(400 + 1e-6);
      expect(sy).toBeGreaterThanOrEqual(-1e-6); expect(sy).toBeLessThanOrEqual(300 + 1e-6);
    }
    // The centre stays in the centre.
    const centre = applyMatrix(matrix, 200, 150);
    near(centre.x, 200); near(centre.y, 150);
  }
});

test('crops move and resize inside the frame and keep a preset aspect', () => {
  const crop = presetCrop('square', 1600, 900);
  expect(moveCrop(crop, 1, 0).x).toBeCloseTo(1 - crop.width, 6);
  expect(moveCrop(crop, -1, 0).x).toBe(0);
  expect(clampCrop({ x: -1, y: 0.9, width: 2, height: 0.5 })).toEqual({ x: 0, y: 0.5, width: 1, height: 0.5 });
  const frame = { width: 1600, height: 900 };
  const smaller = resizeCrop(crop, 'se', -0.1, -0.1, frame, 1);
  near((smaller.width * 1600) / (smaller.height * 900), 1);
  near(smaller.x, crop.x); near(smaller.y, crop.y);
  const free = resizeCrop({ x: 0, y: 0, width: 1, height: 1 }, 'nw', 0.2, 0.1, frame, null);
  near(free.x, 0.2); near(free.y, 0.1); near(free.width, 0.8); near(free.height, 0.9);
});

test('adjustments and filters change pixels, scale with strength and leave the original alone', () => {
  const grey = [120, 130, 140] as const;
  expect(editPixel(...grey, ORIGINAL_EDIT)).toEqual([120, 130, 140]);
  const [r1] = editPixel(...grey, { ...ORIGINAL_EDIT, brightness: 0.5 });
  expect(r1).toBeGreaterThan(120);
  const darker = editPixel(...grey, { ...ORIGINAL_EDIT, brightness: -0.5 });
  expect(darker[0]).toBeLessThan(120);
  const contrast = editPixel(200, 60, 128, { ...ORIGINAL_EDIT, contrast: 0.5 });
  expect(contrast[0]).toBeGreaterThan(200); expect(contrast[1]).toBeLessThan(60);
  const muted = editPixel(200, 60, 60, { ...ORIGINAL_EDIT, saturation: -1 });
  expect(Math.abs(muted[0] - muted[1])).toBeLessThanOrEqual(1);
  const warm = editPixel(...grey, { ...ORIGINAL_EDIT, warmth: 1 });
  expect(warm[0]).toBeGreaterThan(120); expect(warm[2]).toBeLessThan(140);

  const mono = editPixel(200, 60, 30, { ...ORIGINAL_EDIT, filter: 'mono', filterStrength: 1 });
  expect(mono[0]).toBe(mono[1]); expect(mono[1]).toBe(mono[2]);
  const half = editPixel(200, 60, 30, { ...ORIGINAL_EDIT, filter: 'mono', filterStrength: 0.5 });
  expect(half[0]).toBeLessThan(200); expect(half[0]).toBeGreaterThan(mono[0]);
  expect(editPixel(200, 60, 30, { ...ORIGINAL_EDIT, filter: 'mono', filterStrength: 0 })).toEqual([200, 60, 30]);
  for (const filter of ['vivid', 'warm', 'cool', 'faded', 'vintage'] as const) {
    expect(editPixel(200, 60, 30, { ...ORIGINAL_EDIT, filter, filterStrength: 1 })).not.toEqual([200, 60, 30]);
  }

  const data = new Uint8ClampedArray([10, 20, 30, 77, 250, 240, 230, 255]);
  editPixels(data, { ...ORIGINAL_EDIT, filter: 'cool', filterStrength: 1 });
  expect(data[3]).toBe(77);
  expect(data[2]).toBeGreaterThan(30);
});

test('only real changes count as an edit', () => {
  expect(isOriginal(ORIGINAL_EDIT)).toBe(true);
  expect(isOriginal(null)).toBe(true);
  expect(changesGeometry({ ...ORIGINAL_EDIT, straighten: 2 })).toBe(true);
  expect(changesColour({ ...ORIGINAL_EDIT, filter: 'mono', filterStrength: 0 })).toBe(false);
  expect(isOriginal(withAspect(ORIGINAL_EDIT, 'free', 300, 200))).toBe(true);
  expect(isOriginal(withAspect(ORIGINAL_EDIT, 'square', 300, 200))).toBe(false);
});
