import { openLatestOwnPost } from '../latest-own-post';
import { expect, test, type Page } from '@playwright/test';

/** A synthetic 900×600 JPEG: warm red left half, light blue right half. */
async function photo(page: Page) {
  const bytes = await page.evaluate(() => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 900, height: 600 });
    const context = canvas.getContext('2d')!;
    context.fillStyle = '#c4473a';
    context.fillRect(0, 0, 450, 600);
    context.fillStyle = '#8ab4f0';
    context.fillRect(450, 0, 450, 600);
    return canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
  });
  return { name: 'synthetic.jpg', mimeType: 'image/jpeg', buffer: Buffer.from(bytes, 'base64') };
}

test('a photo previewed, cropped square and made black and white in the composer is posted as edited', async ({ page }) => {
  await page.goto('/#posts');
  const composer = page.locator('#main-content [data-post-composer]');
  await composer.locator('input[data-post-attachment]').setInputFiles(await photo(page));
  await expect(composer.getByAltText('Photo preview')).toHaveCount(1);

  await composer.getByRole('button', { name: 'Open photo preview' }).click();
  const viewer = page.getByRole('dialog', { name: 'Attachment preview' });
  await expect(viewer).toBeVisible();
  await viewer.getByRole('button', { name: 'Edit' }).click();
  const editor = page.getByRole('dialog', { name: 'Edit photo' });
  await expect(editor.locator('.photo-editor-area[data-ready]')).toBeVisible();
  await editor.getByRole('button', { name: 'Square', exact: true }).click();
  await editor.getByRole('tab', { name: 'Filters' }).click();
  await editor.getByRole('button', { name: 'Mono' }).click();
  await editor.getByRole('button', { name: 'Done' }).click();
  await expect(editor).toHaveCount(0);
  await expect(composer.locator('[data-applying]')).toHaveCount(0);
  // The viewer shows the edited photo.
  await expect.poll(() => viewer.locator('.stage img').evaluate((image: HTMLImageElement) =>
    image.complete && image.naturalWidth === image.naturalHeight && image.naturalWidth > 0)).toBe(true);
  await viewer.getByRole('button', { name: 'Close fullscreen media' }).click();
  await expect(viewer).toHaveCount(0);

  await composer.getByRole('textbox').fill('Edited on this device');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  const pin = page.locator('#main-content [data-pinned-post]');
  await expect(pin).toContainText('Edited on this device');
  // The posted photo, opened from the row in the full-screen viewer.
  const opened = await openLatestOwnPost(page);
  const posted = await opened.getByRole('img', { name: 'Photo shared with the post', exact: true }).evaluate(async (image: HTMLImageElement) => {
    await image.decode();
    const canvas = Object.assign(document.createElement('canvas'), { width: image.naturalWidth, height: image.naturalHeight });
    const context = canvas.getContext('2d')!;
    context.drawImage(image, 0, 0);
    const pixel = (x: number) => Array.from(context.getImageData(Math.floor(x * canvas.width), canvas.height / 2, 1, 1).data.slice(0, 3));
    return { width: image.naturalWidth, height: image.naturalHeight, left: pixel(0.2), right: pixel(0.8) };
  });
  expect(posted.width).toBe(posted.height);
  // Black and white: no colour left on either half, and the halves still differ in tone.
  for (const [r, g, b] of [posted.left, posted.right]) expect(Math.max(r, g, b) - Math.min(r, g, b)).toBeLessThan(10);
  expect(Math.abs(posted.left[0] - posted.right[0])).toBeGreaterThan(5);
});
