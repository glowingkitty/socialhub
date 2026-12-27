import { expect, test } from '@playwright/test';
import { events, healthy, listen, preview } from '../helpers';

const PRIVATE_NOTE = 'Checked on this device, then end-to-end encrypted. Only people you’ve met can see it.';
const REJECTIONS: [string, string][] = [
  ['noFace', 'We couldn’t clearly see a face. Your private photo should show you, so people you’ve met can recognise you.'],
  ['explicit', 'This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine.'],
  ['invalid', 'This picture couldn’t be prepared. Try another one.'],
  ['notAllowed', 'This picture can’t be used.'],
  ['unavailable', 'Pictures can’t be checked right now. Try again in a few minutes.'],
  ['paused', 'Photo checks are paused on our side, so this picture wasn’t saved. We’ve been alerted and are fixing it; you don’t need to keep trying.'],
  ['suspended', 'Your account is suspended and will be reviewed.'],
];

test('empty private picker: choose a photo, with the encryption note', async ({ page }) => {
  await preview(page, 'ProfileImagePicker');
  await listen(page);
  const picker = page.getByRole('region', { name: 'Private photo' });
  await expect(picker.getByText(PRIVATE_NOTE)).toBeVisible();
  await expect(picker.getByRole('img')).toHaveCount(0);
  await expect(picker.getByRole('button', { name: 'Remove private photo' })).toHaveCount(0);
  await picker.getByLabel('Choose a private photo').setInputFiles({ name: 'me.png', mimeType: 'image/png', buffer: Buffer.from('x') });
  await expect.poll(() => events(page)).toEqual(['choose:me.png']);
  await healthy(page);
});

test('cropping a chosen photo: the square with its circle, zoom, "Use this photo" saves the crop, Cancel goes back', async ({ page }) => {
  await preview(page, 'ProfileImagePicker', 'cropping');
  await listen(page);
  const editor = page.getByRole('group', { name: 'Crop your private photo' });
  await expect(editor).toBeVisible();
  for (const overlay of ['outside', 'square', 'circle', 'circle-corners']) await expect(editor.locator(`[data-overlay="${overlay}"]`)).toHaveCount(1);
  await expect(page.getByRole('img', { name: 'Your private photo' })).toBeVisible();
  await expect(page.locator('.profile-image-picker').getByRole('status')).toContainText('Only the square is uploaded');
  // While cropping there is nothing else to choose.
  await expect(page.getByLabel('Choose a private photo')).toHaveCount(0);
  await page.getByRole('slider', { name: 'Crop your private photo zoom' }).fill('150');
  await page.getByRole('button', { name: 'Use this photo' }).click();
  await page.getByRole('button', { name: 'Cancel' }).click();
  const [saved, cancel] = await events(page);
  expect(JSON.parse(saved.slice('save:'.length))).toEqual({ x: 0.5, y: 0.5, zoom: 1.5 });
  expect(cancel).toBe('cancel');
});

test('repositioning a saved photo opens the editor with "Save position"', async ({ page }) => {
  await preview(page, 'ProfileImagePicker', 'repositioning');
  await expect(page.getByRole('group', { name: 'Crop your private photo' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Save position' })).toBeVisible();
  await preview(page, 'ProfileImagePicker', 'done');
  await listen(page);
  await page.getByRole('button', { name: 'Reposition private photo' }).click();
  await expect.poll(() => events(page)).toEqual(['reposition']);
});

test('checking shows progress and disables choosing', async ({ page }) => {
  await preview(page, 'ProfileImagePicker', 'checking');
  await expect(page.locator('.profile-image-picker').getByRole('status')).toHaveText('Checking your photo…');
  await expect(page.getByLabel('Choose a private photo')).toBeDisabled();
  await expect(page.getByRole('button', { name: 'Use this photo' })).toHaveCount(0);
});

for (const [variant, text] of REJECTIONS) {
  test(`rejection ${variant} is explained inline`, async ({ page }) => {
    await preview(page, 'ProfileImagePicker', variant);
    await expect(page.getByRole('alert')).toHaveText(text);
    await expect(page.getByLabel(/Choose a (private|public) photo/)).toBeEnabled();
    await healthy(page);
  });
}

test('paused checks offer no endless "Try again"', async ({ page }) => {
  await preview(page, 'ProfileImagePicker', 'paused');
  await expect(page.getByRole('alert')).toContainText('paused on our side');
  await expect(page.getByRole('button', { name: 'Try again' })).toHaveCount(0);
  await healthy(page);
});

test('an unavailable check can be retried with the same photo', async ({ page }) => {
  await preview(page, 'ProfileImagePicker', 'unavailable');
  await listen(page);
  await page.getByRole('button', { name: 'Try again' }).click();
  await expect.poll(() => events(page)).toEqual(['save']);
});

test('guideline rejection links the community guidelines', async ({ page }) => {
  await preview(page, 'ProfileImagePicker', 'guidelines');
  await expect(page.getByRole('alert')).toContainText('This picture breaks the community guidelines.');
  await page.getByRole('button', { name: 'Read the community guidelines' }).click();
  await expect(page.getByRole('dialog', { name: /guidelines/i })).toBeVisible();
});

test('saved public photo: no AI label (no outside check), with change and remove', async ({ page }) => {
  await preview(page, 'ProfileImagePicker', 'publicDone');
  await listen(page);
  const picker = page.getByRole('region', { name: 'Public photo' });
  await expect(picker.getByRole('img', { name: 'Your public photo' })).toBeVisible();
  await expect(picker.locator('[data-media-badge="ai"]')).toHaveCount(0);
  await expect(picker.getByRole('status')).toHaveText('Saved.');
  await expect(picker.getByText('Change photo')).toBeVisible();
  await picker.getByRole('button', { name: 'Remove public photo' }).click();
  await expect.poll(() => events(page)).toEqual(['remove']);
});

test('signup requires the private photo and allows skipping the public photo', async ({ page }) => {
  await preview(page, 'ProfilePhotosStep', 'privateNamed');
  await listen(page);
  await expect(page.getByRole('heading', { name: 'Add a photo of your face' })).toBeVisible();
  await expect(page.getByText('Step 2 of 5 · photo required')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Continue' })).toBeDisabled();
  await preview(page, 'ProfilePhotosStep', 'privateDone');
  await listen(page);
  await page.getByRole('button', { name: 'Continue' }).click();
  await expect.poll(() => events(page)).toEqual(['continue']);

  await preview(page, 'ProfilePhotosStep', 'privateChecking');
  await expect(page.getByRole('button', { name: 'Continue' })).toBeDisabled();

  await preview(page, 'ProfilePhotosStep', 'public');
  await listen(page);
  await expect(page.getByText('Step 1 of 5 · optional')).toBeVisible();
  await page.getByRole('button', { name: 'Skip for now' }).click();
  await expect.poll(() => events(page)).toEqual(['skip']);

  await preview(page, 'ProfilePhotosStep', 'publicDone');
  await listen(page);
  await expect(page.getByRole('heading', { name: 'Add a public photo' })).toBeVisible();
  await page.getByRole('button', { name: 'Continue' }).click();
  await expect.poll(() => events(page)).toEqual(['continue']);
});

test('a private picture without a face: only "Choose another" and "Cancel"', async ({ page }) => {
  for (const variant of ['noFace']) {
    await preview(page, 'ProfileImagePicker', variant);
    await listen(page);
    await expect(page.locator('.pip-actions > *')).toHaveText(['Choose another', 'Cancel']);
    await expect(page.getByRole('button', { name: 'Try again' })).toHaveCount(0);
    await expect(page.locator('[data-media-badge="ai"]')).toHaveCount(0);
    await page.getByRole('button', { name: 'Cancel' }).click();
    await expect.poll(() => events(page)).toEqual(['cancel']);
  }
});

test('header: a private picture and background still on their way show the loading fill, never the public ones', async ({ page }) => {
  // Marco, 7 Dec 2026 (docs/specs/profile-images.md "Own devices").
  for (const variant of ['ownPrivateLoading', 'connectedPrivateLoading']) {
    await preview(page, 'ProfileHeader', variant);
    const portrait = page.locator('img.portrait');
    await expect(portrait).toHaveAttribute('data-loading', 'private');
    await expect(portrait).toHaveAttribute('src', /^data:image\/svg\+xml;utf8,.*data-loading/);
    await expect(page.locator('.header-bg[data-loading="private"] img')).toHaveAttribute('src', /data-loading/);
    await expect(page.locator('.portrait-ai, .header-ai')).toHaveCount(0);
    await healthy(page);
  }
});

for (const [width, height] of [[390, 844], [1440, 900]]) {
  test(`picker fits at ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    for (const variant of ['', 'noFace', 'publicDone', 'guidelines', 'cropping']) {
      await preview(page, 'ProfileImagePicker', variant);
      const box = (await page.locator('.profile-image-picker').boundingBox())!;
      expect(box.x).toBeGreaterThanOrEqual(0);
      expect(box.x + box.width).toBeLessThanOrEqual(width);
      const actions = await page.locator('.pip-actions > *').evaluateAll((items) => items.map((item) => item.getBoundingClientRect().right));
      for (const right of actions) expect(right).toBeLessThanOrEqual(box.x + box.width);
    }
  });
}
