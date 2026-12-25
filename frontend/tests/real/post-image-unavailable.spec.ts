import { expect, test } from '@playwright/test';
import { account, opened, signUp } from './backend';
import { proofCaptions } from './proof';
import { inNewLook } from '../refined';

// Marco, 12 Dec 2026 (iPhone build 202612120018): post photos stayed grey placeholders. A photo
// that cannot be decrypted is tried again, then says "not available" with Try again, and Try
// again brings it back once the media can be read. Never a silent placeholder.
test('a post photo that cannot be loaded says so and Try again brings it back', async ({ page }, info) => {
  const captions = proofCaptions(info);
  await signUp(page, account('imageunavailable'));
  await page.goto('/#posts');
  await opened(page);
  const bytes = await page.evaluate(() => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 1200, height: 900 });
    const ctx = canvas.getContext('2d')!;
    ctx.fillStyle = '#3d7a5a';
    ctx.fillRect(0, 0, 1200, 900);
    return canvas.toDataURL('image/png').split(',')[1];
  });
  const form = page.getByRole('form', { name: 'Create a post' });
  await form.getByRole('textbox', { name: 'Your post' }).fill('Photo that fails to load');
  await form.locator('input[accept]:not([capture])').setInputFiles({
    name: 'green.png', mimeType: 'image/png', buffer: Buffer.from(bytes, 'base64'),
  });
  await expect(form.getByRole('list', { name: 'Attachments' }).getByRole('listitem')).toHaveCount(1);
  await form.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(page.locator('[data-pinned-post]')).toContainText('Photo that fails to load', { timeout: 45_000 });

  // A fresh start: no decrypted copy in this tab and no sealed feed copy, and every media chunk
  // download fails (as on a device that cannot read or store the media).
  let failing = true;
  let attempts = 0;
  await page.route(/\/media\/[^/]+\/chunks\/\d+(?:\?|$)/, async (route) => {
    if (route.request().method() === 'GET' && failing) {
      attempts++;
      await route.fulfill({ status: 503, contentType: 'application/json', body: '{"error":"busy"}' });
      return;
    }
    await route.continue();
  });
  await page.evaluate((name) => new Promise<void>((resolve) => {
    const request = indexedDB.deleteDatabase(name);
    request.onsuccess = request.onerror = request.onblocked = () => resolve();
  }), 'socialhub-feed-v1');
  await page.reload();
  await opened(page);
  // The refined row is one button; the own posts are on the profile's Posts tab either way.
  if (await inNewLook(page)) {
    await page.goto('/profile');
    await opened(page);
    await page.getByRole('tab', { name: 'Posts', exact: true }).click();
  } else await page.locator('[data-pinned-post]').getByRole('button', { name: 'Open your profile' }).click();
  // The profile's Posts tab: a card says it in full, a grid tile in short.
  const note = page.getByRole('group', { name: 'Photo or video not available' }).or(page.locator('.post-grid-unavailable'));
  await expect(note.first()).toBeVisible({ timeout: 30_000 });
  expect(attempts).toBeGreaterThanOrEqual(3);
  captions.endStep('Every download failed: after two retries the post says its photo is not available.');

  const retry = page.getByRole('group', { name: 'Photo or video not available' }).getByRole('button', { name: 'Try again' });
  failing = false;
  if (await retry.count()) await retry.first().click();
  else await page.reload();
  await expect(note).toHaveCount(0, { timeout: 30_000 });
  captions.endStep('Once the media can be read again, Try again (or a refresh) shows the photo.');
});
