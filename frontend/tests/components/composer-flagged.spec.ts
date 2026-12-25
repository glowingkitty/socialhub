import { isRefined } from '../post-composer';
import { expect, test, type Page } from '@playwright/test';
import { preview } from '../helpers';

// A rejected public post (owner decisions, 30 Nov 2026; docs/specs/posting.md "Strikes"): the
// composer marks exactly what the check flagged, Post waits until it is removed or changed, the
// same image attached again is caught on this device by its content hash, and the composer never
// mentions strikes. The preview's Post answers like the server (PostComposer.preview.ts).
test.use({ locale: 'en-US', timezoneId: 'UTC' });

/** A generated 480×320 PNG (never external media). */
async function photo(page: Page, colour = '#2a8a80') {
  const bytes = await page.evaluate((colour) => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 480, height: 320 });
    const context = canvas.getContext('2d')!;
    context.fillStyle = colour;
    context.fillRect(0, 0, 480, 320);
    context.fillStyle = '#1c1c3a';
    context.fillRect(30, 30, 50, 50);
    return canvas.toDataURL('image/png').split(',')[1];
  }, colour);
  return { name: 'synthetic.png', mimeType: 'image/png', buffer: Buffer.from(bytes, 'base64') };
}

const NO_STRIKES = /strike|warning|violation within|suspends your account/i;

test('a flagged image is marked "Remove this image" with the reason; Post waits; the same image again is blocked here', async ({ page }) => {
  await preview(page, 'PostComposer', 'flagImageOnPost');
  const form = page.getByRole('form', { name: 'Create a post' });
  const file = await photo(page);
  await form.locator('input[data-post-attachment]').setInputFiles(file);
  await expect(form.getByAltText('Photo preview')).toHaveCount(1);
  const post = form.getByRole('button', { name: 'Post', exact: true });
  await post.click();

  const tile = form.locator('.composer-media-preview[data-flagged]');
  await expect(tile).toHaveCount(1);
  await expect(tile).toHaveAttribute('data-flagged', 'violence');
  const remove = tile.getByRole('button', { name: 'Remove this image' });
  await expect(remove).toBeVisible();
  const note = form.locator('[data-flag-note="media"]');
  await expect(note).toContainText('The marked image breaks the community guidelines: graphic violence.');
  await expect(note).toContainText('It shows or glorifies graphic violence.');
  await expect(remove).toHaveAccessibleDescription(/graphic violence/);
  await expect(form.getByRole('alert').filter({ hasText: 'This post violates the community guidelines' })).toContainText('Remove the marked image');
  await expect(post).toHaveCount(0);
  await expect(form).not.toContainText(NO_STRIKES);

  await remove.click();
  await expect(form.locator('.composer-media-preview')).toHaveCount(0);
  await expect(post).toBeEnabled();

  // The same picture attached again is recognised on this device and never sent.
  await form.locator('input[data-post-attachment]').setInputFiles(file);
  await expect(form.getByAltText('Photo preview')).toHaveCount(1);
  await expect(form.locator('.composer-media-preview[data-flagged]')).toHaveCount(1);
  await expect(post).toHaveCount(0);
  await form.getByRole('button', { name: 'Remove this image' }).click();

  // A different picture is fine.
  await form.locator('input[data-post-attachment]').setInputFiles(await photo(page, '#e8b04a'));
  await expect(form.getByAltText('Photo preview')).toHaveCount(1);
  await expect(form.locator('.composer-media-preview[data-flagged]')).toHaveCount(0);
  await expect(post).toBeEnabled();
});

test('flagged text is highlighted with the reason until it changes', async ({ page }) => {
  await preview(page, 'PostComposer', 'flagTextOnPost');
  const form = page.getByRole('form', { name: 'Create a post' });
  const field = form.getByRole('textbox', { name: 'Your post' });
  const post = form.getByRole('button', { name: 'Post', exact: true });
  await post.click();
  await expect(field).toHaveAttribute('data-flagged', 'true');
  await expect(field).toHaveAttribute('aria-invalid', 'true');
  await expect(field).toHaveAccessibleDescription(/threat of violence/);
  await expect(form.locator('[data-flag-note="text"]')).toContainText('This text breaks the community guidelines: threat of violence.');
  await expect(form.locator('[data-flag-note="text"]')).toContainText('It looks like a threat of violence.');
  await expect(post).toHaveCount(0);
  await expect(form).not.toContainText(NO_STRIKES);
  await field.fill('See you at the market.');
  await expect(field).not.toHaveAttribute('data-flagged');
  await expect(form.locator('[data-flag-note="text"]')).toHaveCount(0);
  await expect(post).toBeEnabled();
});

test('static states: marked image and highlighted text', async ({ page }) => {
  await preview(page, 'PostComposer', 'flaggedImage');
  await expect(page.locator('.composer-media-preview[data-flagged]')).toHaveCount(1);
  await expect(page.locator('.composer-media-preview:not([data-flagged])')).toHaveCount(1);
  await expect(page.getByRole('button', { name: 'Post', exact: true })).toHaveCount(0);
  await preview(page, 'PostComposer', 'blockedText');
  await expect(page.getByRole('textbox', { name: 'Your post' })).toHaveAttribute('data-flagged', 'true');
  await expect(page.getByRole('alert').filter({ hasText: 'This post violates the community guidelines: threat of violence' })).toBeVisible();
  await expect(page.locator('form')).not.toContainText(NO_STRIKES);
});

test('the composer shows "You can post again on <date>" only while posting is restricted', async ({ page }) => {
  await preview(page, 'PostComposer', 'publicPaused');
  // The refined box says it in "Who can see it?", which this preview opens.
  const paused = await isRefined(page) ? page.getByRole('dialog', { name: 'Who can see it?' }) : page.locator('[data-paused-notice]');
  await expect(paused).toContainText(/You can post publicly again on \d+ \w+ 20\d\d\./);
  await expect(paused).toContainText('Moderation status');
  await expect(page.locator('form')).not.toContainText(NO_STRIKES);
  await preview(page, 'PostComposer', 'suspended');
  await expect(page.locator('[data-suspended-notice]')).toContainText(/You can post again on \d+ \w+ 20\d\d\./);
  await expect(page.getByRole('textbox', { name: 'Your post' })).toBeDisabled();
  await preview(page, 'PostComposer', 'suspendedReview');
  await expect(page.locator('[data-suspended-notice]')).toContainText('You can post again once a person has reviewed it');
  await preview(page, 'PostComposer', 'normalPublicDraft');
  await expect(page.locator('[data-suspended-notice], [data-paused-notice]')).toHaveCount(0);
  await expect(page.locator('form')).not.toContainText(/You can post again/);
});
