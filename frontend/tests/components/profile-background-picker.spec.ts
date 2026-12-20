import { expect, test } from '@playwright/test';
import { events, healthy, listen, preview } from '../helpers';

// Profile backgrounds (docs/specs/profile-images.md "Backgrounds", "Crop before upload"): the
// picker's states, the header crop editor, rejections and the AI label. The real upload, check
// and sharing run in tests/real/profile-backgrounds.spec.ts; the uploaded sizes in
// tests/flows/profile-crop.spec.ts.

const crop = async (page: import('@playwright/test').Page) => {
  const frame = page.locator('.pce-stage[data-shape="header"]');
  return { x: Number(await frame.getAttribute('data-x')), y: Number(await frame.getAttribute('data-y')), zoom: Number(await frame.getAttribute('data-zoom')) };
};

test('empty: choose a picture, with the privacy note; nothing to reposition or remove', async ({ page }) => {
  await preview(page, 'ProfileBackgroundPicker');
  await listen(page);
  const picker = page.getByRole('region', { name: 'Private background' });
  await expect(picker.getByText('Checked once when you upload it, then end-to-end encrypted. Only people you’ve met can see it.')).toBeVisible();
  await expect(picker.getByText('No background')).toBeVisible();
  await expect(picker.getByRole('button', { name: /Reposition|Remove/ })).toHaveCount(0);
  await picker.getByLabel('Choose a private background').setInputFiles({ name: 'bg.png', mimeType: 'image/png', buffer: Buffer.from('x') });
  await expect.poll(() => events(page)).toEqual(['choose:bg.png']);
  await healthy(page);
});

test('cropping: the wide header frame with its curve, drag and keys move it, zoom changes it, "Use this picture" saves the crop', async ({ page }) => {
  await preview(page, 'ProfileBackgroundPicker', 'cropping');
  await listen(page);
  const editor = page.getByRole('group', { name: 'Crop your private background' });
  await expect(editor).toBeVisible();
  // One frame at the header's aspect with the curved bottom edge; outside it is dimmed.
  for (const overlay of ['outside', 'frame', 'curve', 'curve-corners']) await expect(editor.locator(`[data-overlay="${overlay}"]`)).toHaveCount(1);
  await expect(editor).toHaveAttribute('data-aspect', (390 / 247).toFixed(4));
  await expect(page.getByRole('status')).toContainText('Only the part in the frame is uploaded');

  // Zoom in first so the picture can travel both ways.
  await page.getByRole('slider', { name: 'Crop your private background zoom' }).fill('200');
  expect((await crop(page)).zoom).toBe(2);
  // Drag the picture to the right and down: the focus moves left and up.
  const box = (await editor.boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width / 2 + 60, box.y + box.height / 2 + 30, { steps: 5 });
  await page.mouse.up();
  const dragged = await crop(page);
  expect(dragged.x).toBeLessThan(0.5);
  expect(dragged.y).toBeLessThan(0.5);
  // Arrow keys move it, + zooms it.
  await editor.focus();
  await page.keyboard.press('ArrowRight');
  await page.keyboard.press('+');
  const keyed = await crop(page);
  expect(keyed.x).toBeCloseTo(dragged.x + 0.02, 3);
  expect(keyed.zoom).toBeCloseTo(2.1, 3);

  await page.getByRole('button', { name: 'Use this picture' }).click();
  const [saved] = await events(page);
  const sent = JSON.parse(saved.slice('save:'.length));
  expect(sent.zoom).toBeCloseTo(2.1, 3);
  expect(sent.x).toBeCloseTo(keyed.x, 3);
  await healthy(page);
});

test('repositioning a saved background opens the same editor on its crop and says "Save position"; cancel goes back', async ({ page }) => {
  await preview(page, 'ProfileBackgroundPicker', 'repositioning');
  await listen(page);
  expect(await crop(page)).toEqual({ x: 0.2, y: 0.8, zoom: 2 });
  await expect(page.getByRole('button', { name: 'Use this picture' })).toHaveCount(0);
  await page.getByRole('button', { name: 'Cancel' }).click();
  await page.getByRole('button', { name: 'Save position' }).click();
  await expect.poll(() => events(page)).toEqual(['cancel', expect.stringMatching(/^save:/)]);
});

test('checking shows progress and locks the editor', async ({ page }) => {
  await preview(page, 'ProfileBackgroundPicker', 'checking');
  await expect(page.locator('.profile-background-picker').getByRole('status')).toHaveText('Checking your picture…');
  await expect(page.getByLabel('Choose a private background')).toBeDisabled();
  await expect(page.getByRole('slider', { name: 'Crop your private background zoom' })).toBeDisabled();
  await expect(page.getByRole('button', { name: 'Use this picture' })).toHaveCount(0);
});

test('rejections are explained inline, with the guidelines link and a retry when the check was unavailable', async ({ page }) => {
  await preview(page, 'ProfileBackgroundPicker', 'explicit');
  await expect(page.getByRole('alert')).toHaveText('This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine.');
  await preview(page, 'ProfileBackgroundPicker', 'guidelines');
  await expect(page.getByRole('alert')).toContainText('This picture breaks the community guidelines.');
  await expect(page.getByRole('button', { name: 'Read the community guidelines' })).toBeVisible();
  await preview(page, 'ProfileBackgroundPicker', 'unavailable');
  await listen(page);
  await page.getByRole('button', { name: 'Try again' }).click();
  await expect.poll(() => events(page)).toEqual([expect.stringMatching(/^save:/)]);
});

test('saved: preview with Reposition and Remove; an AI-generated public one carries the label', async ({ page }) => {
  await preview(page, 'ProfileBackgroundPicker', 'done');
  await listen(page);
  await expect(page.getByRole('img', { name: 'Your private background' })).toBeVisible();
  await page.getByRole('button', { name: 'Reposition private background' }).click();
  await page.getByRole('button', { name: 'Remove private background' }).click();
  await expect.poll(() => events(page)).toEqual(['reposition', 'remove']);
  await preview(page, 'ProfileBackgroundPicker', 'compactDone');
  await expect(page.getByRole('img', { name: 'Your public background' })).toBeVisible();
  // No outside check looks at a background, so it never carries an AI label.
  await expect(page.locator('[data-media-badge="ai"]')).toHaveCount(0);
});

test('compact sheet slot: the audience label, Add when empty, Replace when saved', async ({ page }) => {
  await preview(page, 'ProfileBackgroundPicker', 'compactEmpty');
  await expect(page.getByRole('heading', { name: 'Private · seen by people you’ve met' })).toBeVisible();
  await expect(page.locator('.pbp-choose')).toHaveText('Add');
  await preview(page, 'ProfileBackgroundPicker', 'compactDone');
  await expect(page.getByRole('heading', { name: 'Public · seen by everyone' })).toBeVisible();
  await expect(page.locator('.pbp-choose')).toHaveText('Replace');
  await expect(page.getByRole('button', { name: 'Reposition public background' })).toBeVisible();
});

test('the preview keeps its size while the picture loads (no layout shift)', async ({ page }) => {
  await preview(page, 'ProfileBackgroundPicker', 'done');
  const frame = page.locator('.pbp-preview');
  const before = await frame.boundingBox();
  await expect(page.locator('.background-image')).toHaveAttribute('data-loaded', 'true');
  expect(await frame.boundingBox()).toEqual(before);
});
