import { expect, test } from '@playwright/test';
import { events, healthy, listen, preview } from '../helpers';

const PRIVATE_NOTE = 'Checked on this device, then end-to-end encrypted. Only people you’ve met can see it.';
const REJECTIONS: [string, string][] = [
  ['noFace', 'We couldn’t clearly see a face. Your private photo should show you, so people you’ve met can recognise you.'],
  ['aiGenerated', 'AI-generated images aren’t allowed as your private profile picture, because people you’ve met need to recognise you.'],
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

test('saved public photo labelled AI generated, with change and remove', async ({ page }) => {
  await preview(page, 'ProfileImagePicker', 'publicDoneAi');
  await listen(page);
  const picker = page.getByRole('region', { name: 'Public photo' });
  await expect(picker.getByRole('img', { name: 'Your public photo' })).toBeVisible();
  await expect(picker.locator('[data-media-badge="ai"]')).toContainText('AI generated');
  await expect(picker.getByRole('status')).toContainText('AI generated');
  await expect(picker.getByText('Change photo')).toBeVisible();
  await picker.getByRole('button', { name: 'Remove public photo' }).click();
  await expect.poll(() => events(page)).toEqual(['remove']);
});

test('signup requires the private photo and allows skipping the public photo', async ({ page }) => {
  await preview(page, 'ProfilePhotosStep', 'privateNamed');
  await listen(page);
  await expect(page.getByRole('heading', { name: 'Introduce yourself' })).toBeVisible();
  await expect(page.getByText('Step 1 of 5 · photo required')).toBeVisible();
  await expect(page.getByRole('button', { name: 'Continue' })).toBeDisabled();
  await preview(page, 'ProfilePhotosStep', 'privateDone');
  await listen(page);
  await page.getByRole('button', { name: 'Continue' }).click();
  await expect.poll(() => events(page)).toEqual(['continue']);

  await preview(page, 'ProfilePhotosStep', 'privateChecking');
  await expect(page.getByRole('button', { name: 'Continue' })).toBeDisabled();

  await preview(page, 'ProfilePhotosStep', 'public');
  await listen(page);
  await expect(page.getByText('Step 2 of 5 · optional')).toBeVisible();
  await page.getByRole('button', { name: 'Skip for now' }).click();
  await expect.poll(() => events(page)).toEqual(['skip']);

  await preview(page, 'ProfilePhotosStep', 'publicDoneAi');
  await listen(page);
  await expect(page.getByRole('heading', { name: 'Add a public photo' })).toBeVisible();
  await page.getByRole('button', { name: 'Continue' }).click();
  await expect.poll(() => events(page)).toEqual(['continue']);
});

test('an AI-generated private picture: the "recognise you" sentence, only "Choose another" and "Cancel"', async ({ page }) => {
  for (const variant of ['aiGenerated', 'noFace']) {
    await preview(page, 'ProfileImagePicker', variant);
    await listen(page);
    if (variant === 'aiGenerated') await expect(page.getByRole('alert')).toHaveText('AI-generated images aren’t allowed as your private profile picture, because people you’ve met need to recognise you.');
    await expect(page.locator('.pip-actions > *')).toHaveText(['Choose another', 'Cancel']);
    await expect(page.getByRole('button', { name: 'Try again' })).toHaveCount(0);
    await expect(page.locator('[data-media-badge="ai"]')).toHaveCount(0);
    await page.getByRole('button', { name: 'Cancel' }).click();
    await expect.poll(() => events(page)).toEqual(['cancel']);
  }
  await preview(page, 'ProfilePhotosStep', 'privateAi');
  await expect(page.getByRole('alert')).toContainText('people you’ve met need to recognise you');
  await expect(page.locator('.pip-actions > *')).toHaveText(['Choose another', 'Cancel']);
});

test('a private picture never carries the AI label, even if its state says so', async ({ page }) => {
  await preview(page, 'ProfileImagePicker', 'privateDoneAi');
  await expect(page.getByRole('img', { name: 'Your private photo' })).toBeVisible();
  await expect(page.locator('[data-media-badge="ai"]')).toHaveCount(0);
});

/** Centre of a locator's box. */
async function centre(locator: import('@playwright/test').Locator) {
  const box = (await locator.boundingBox())!;
  return { x: box.x + box.width / 2, y: box.y + box.height / 2, box };
}

test('header: an AI public picture’s icon sits centred on the circle’s bottom edge, an AI background’s at the top centre', async ({ page }) => {
  for (const variant of ['connectedAi', 'bothAi']) {
    await preview(page, 'ProfileHeader', variant);
    const label = page.locator('.portrait-wrap .portrait-ai');
    await expect(label).toContainText('AI generated');
    await expect(label).toHaveClass(/icon-only/);
    const icon = await centre(label);
    const circle = await centre(page.locator('img.portrait'));
    expect(Math.abs(icon.x - circle.x)).toBeLessThanOrEqual(2);
    expect(Math.abs(icon.y - (circle.box.y + circle.box.height))).toBeLessThanOrEqual(2);
  }
  await expect(page.locator('.header-ai')).toHaveCount(1);
  await preview(page, 'ProfileHeader', 'backgroundAi');
  await expect(page.locator('.portrait-ai')).toHaveCount(0);
  const header = await centre(page.locator('.profile-header'));
  const label = await centre(page.locator('.profile-header > .header-ai'));
  expect(Math.abs(label.x - header.x)).toBeLessThanOrEqual(2);
  expect(label.box.y - header.box.y).toBeLessThanOrEqual(30);
  expect(label.box.y + label.box.height).toBeLessThan((await page.locator('.portrait-wrap').boundingBox())!.y);
  await healthy(page);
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

test('People cards: an AI picture’s icon centred under the picture above the name, an AI background’s at the top centre', async ({ page }) => {
  await preview(page, 'ProfileCard', 'aiPicture');
  await expect(page.getByRole('button', { name: /profile picture AI generated/ })).toBeVisible();
  await expect(page.locator('.background-ai')).toHaveCount(0);

  await preview(page, 'ProfileCard', 'aiBoth');
  const card = page.getByRole('button', { name: /profile picture AI generated, background AI generated/ });
  await expect(card).toBeVisible();
  const picture = await centre(page.locator('.profile-card .portrait'));
  const pictureLabel = await centre(page.locator('.profile-card .portrait-ai'));
  const name = (await page.locator('.profile-card .identity strong').boundingBox())!;
  expect(Math.abs(pictureLabel.x - picture.x)).toBeLessThanOrEqual(2);
  expect(pictureLabel.box.y + pictureLabel.box.height).toBeLessThanOrEqual(name.y);
  expect(picture.box.y + picture.box.height - (pictureLabel.box.y + pictureLabel.box.height)).toBeLessThanOrEqual(name.height + 20);
  const cardBox = await centre(card);
  const backgroundLabel = await centre(page.locator('.profile-card > .background-ai'));
  expect(Math.abs(backgroundLabel.x - cardBox.x)).toBeLessThanOrEqual(2);
  expect(backgroundLabel.box.y - cardBox.box.y).toBeLessThanOrEqual(10);
  await expect(page.locator('.profile-card > .background-ai')).toHaveCSS('opacity', '1');

  // Picture over the whole card at rest: its icon is centred on the card; the background (and its
  // label) shows on hover, when the picture shrinks into the corner.
  await preview(page, 'ProfileCard', 'aiBothReveal');
  const reveal = await centre(page.locator('.profile-card'));
  expect(Math.abs((await centre(page.locator('.profile-card .portrait-ai'))).x - reveal.x)).toBeLessThanOrEqual(2);
  await expect(page.locator('.profile-card > .background-ai')).toHaveCSS('opacity', '0');
  await healthy(page);
});

test('full screen: an AI picture shows the post viewer’s “AI generated” label top right, next to Close', async ({ page }) => {
  await preview(page, 'AvatarViewer', 'ai');
  const viewer = page.getByRole('dialog', { name: 'Profile picture' });
  const label = viewer.locator('[data-media-badge="ai"]');
  await expect(label).toHaveText('AI generated');
  await expect(label).toHaveClass(/viewer-ai/);
  await expect(label).toHaveClass(/ai-badge/);
  await expect(label).not.toHaveClass(/icon-only/);
  const close = await centre(viewer.getByRole('button', { name: 'Close', exact: true }));
  const pill = await centre(label);
  expect(Math.abs(pill.y - close.y)).toBeLessThanOrEqual(2);
  expect(close.box.x - (pill.box.x + pill.box.width)).toBeGreaterThanOrEqual(0);
  expect(close.box.x - (pill.box.x + pill.box.width)).toBeLessThanOrEqual(16);
  await preview(page, 'AvatarViewer');
  await expect(page.locator('[data-media-badge="ai"]')).toHaveCount(0);
});

for (const [width, height] of [[390, 844], [1440, 900]]) {
  test(`picker fits at ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height });
    for (const variant of ['', 'noFace', 'publicDoneAi', 'guidelines', 'cropping']) {
      await preview(page, 'ProfileImagePicker', variant);
      const box = (await page.locator('.profile-image-picker').boundingBox())!;
      expect(box.x).toBeGreaterThanOrEqual(0);
      expect(box.x + box.width).toBeLessThanOrEqual(width);
      const actions = await page.locator('.pip-actions > *').evaluateAll((items) => items.map((item) => item.getBoundingClientRect().right));
      for (const right of actions) expect(right).toBeLessThanOrEqual(box.x + box.width);
    }
  });
}
