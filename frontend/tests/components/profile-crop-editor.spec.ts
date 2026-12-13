import { expect, test } from '@playwright/test';
import { events, healthy, listen, preview } from '../helpers';

// The crop editor (docs/specs/profile-images.md "Crop before upload"): a square with the
// avatar's circle for pictures, the header's wide frame with its curve for backgrounds; the
// whole picture shows, dimmed outside the frame. Pickers and uploads: profile-image-picker,
// profile-background-picker and flows/profile-crop.

const last = async (page: import('@playwright/test').Page) => {
  const list = await events(page) as string[];
  return JSON.parse(list[list.length - 1].slice('change:'.length));
};

test('picture: a square frame with the circle inside, dimmed outside and in the corners', async ({ page }) => {
  await preview(page, 'ProfileCropEditor');
  const editor = page.getByRole('group', { name: 'Crop your private photo' });
  await expect(editor).toHaveAttribute('data-shape', 'picture');
  const bbox = (selector: string) => editor.locator(selector).evaluate((el: SVGGraphicsElement) => { const b = el.getBBox(); return { x: b.x, y: b.y, width: b.width, height: b.height }; });
  const square = await bbox('[data-overlay="square"]');
  const circle = await bbox('[data-overlay="circle"]');
  expect(square.width).toBeCloseTo(square.height, 0);
  for (const key of ['x', 'y', 'width', 'height'] as const) expect(Math.abs(circle[key] - square[key])).toBeLessThan(1);
  // The dim layers: outside the square darker than the corners between square and circle.
  const fill = (selector: string) => editor.locator(selector).evaluate((el) => getComputedStyle(el).fill);
  expect(await fill('[data-overlay="outside"]')).not.toBe(await fill('[data-overlay="circle-corners"]'));
  // The portrait picture (480 × 600) shows beyond the square above and below it.
  const picture = (await editor.locator('img').boundingBox())!;
  const stage = (await editor.boundingBox())!;
  expect(picture.y).toBeLessThan(stage.y + square.y - 1);
  await healthy(page);
});

test('header: the wide frame at the header aspect with the curved edge and the portrait hint', async ({ page }) => {
  await preview(page, 'ProfileCropEditor', 'header');
  const editor = page.getByRole('group', { name: 'Crop your public background' });
  await expect(editor).toHaveAttribute('data-shape', 'header');
  const frame = await editor.locator('[data-overlay="frame"]').evaluate((el: SVGGraphicsElement) => { const b = el.getBBox(); return { width: b.width, height: b.height }; });
  expect(frame.width / frame.height).toBeCloseTo(390 / 247, 2);
  await expect(editor.locator('[data-overlay="curve"]')).toHaveCount(1);
  await expect(editor.locator('[data-overlay="curve-corners"]')).toHaveCount(1);
  await expect(editor.locator('.pce-portrait')).toHaveCount(1);
});

test('drag, wheel, keys and the slider report the new crop; disabled ignores them', async ({ page }) => {
  await preview(page, 'ProfileCropEditor', 'pictureZoomed');
  await listen(page);
  const editor = page.getByRole('group', { name: 'Crop your private photo' });
  await expect(editor.locator('img')).toBeVisible();
  const box = (await editor.boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width / 2 - 40, box.y + box.height / 2, { steps: 4 });
  await page.mouse.up();
  // Dragging the picture left moves the crop right.
  expect((await last(page)).x).toBeGreaterThan(0.2);
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.wheel(0, -200);
  await expect.poll(async () => (await last(page)).zoom).toBeGreaterThan(2);
  await editor.focus();
  await page.keyboard.press('ArrowDown');
  expect((await last(page)).y).toBeCloseTo(0.32, 3);
  await page.getByRole('slider', { name: 'Crop your private photo zoom' }).fill('400');
  expect((await last(page)).zoom).toBe(4);

  await preview(page, 'ProfileCropEditor', 'disabled');
  await listen(page);
  await page.getByRole('group', { name: 'Crop your private photo' }).focus();
  await page.keyboard.press('ArrowDown');
  await expect(page.getByRole('slider', { name: 'Crop your private photo zoom' })).toBeDisabled();
  expect(await events(page)).toEqual([]);
});
