import { expect, test, type Page } from '@playwright/test';
import { account, opened, signUp } from './backend';
import { proofCaptions } from './proof';

function savedBytes(page: Page) {
  return page.evaluate(() => new Promise<number>((resolve) => {
    const open = indexedDB.open('socialhub-feed-v1');
    open.onupgradeneeded = () => open.transaction?.abort();
    open.onerror = () => resolve(0);
    open.onsuccess = () => {
      const db = open.result;
      const read = db.transaction('lists').objectStore('lists').get('current');
      read.onerror = () => { db.close(); resolve(0); };
      read.onsuccess = () => { db.close(); resolve(read.result?.data?.byteLength ?? 0); };
    };
  }));
}

test('reloading an encrypted post reuses its full photo without fetching a media chunk', async ({ page }, info) => {
  const captions = proofCaptions(info);
  await signUp(page, account('imagecache'));
  await page.goto('/#posts');
  await opened(page);
  const bytes = await page.evaluate(() => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 1400, height: 1000 });
    const ctx = canvas.getContext('2d')!;
    const gradient = ctx.createLinearGradient(0, 0, 1400, 1000);
    gradient.addColorStop(0, '#694dd4');
    gradient.addColorStop(1, '#f4a442');
    ctx.fillStyle = gradient;
    ctx.fillRect(0, 0, 1400, 1000);
    return canvas.toDataURL('image/png').split(',')[1];
  });
  const form = page.getByRole('form', { name: 'Create a post' });
  await form.getByRole('textbox', { name: 'Your post' }).fill('Encrypted photo cache benchmark');
  await form.locator('input[accept]:not([capture])').setInputFiles({
    name: 'gradient.png', mimeType: 'image/png', buffer: Buffer.from(bytes, 'base64'),
  });
  await expect(form.getByRole('list', { name: 'Attachments' }).getByRole('listitem')).toHaveCount(1);
  await form.getByRole('button', { name: 'Post', exact: true }).click();
  const pinned = page.locator('[data-pinned-post]');
  await expect(pinned).toContainText('Encrypted photo cache benchmark', { timeout: 45_000 });

  let chunks = 0;
  // A fixed delay makes the transport cost repeatable and is counted per signed media chunk.
  await page.route(/\/media\/[^/]+\/chunks\/\d+(?:\?|$)/, async (route) => {
    if (route.request().method() === 'GET') {
      chunks++;
      await new Promise((resolve) => setTimeout(resolve, 120));
    }
    await route.continue();
  });
  const full = page.locator('dialog.media-viewer .viewer-media img');
  async function openPhoto() {
    await pinned.getByRole('button', { name: /Encrypted photo cache benchmark/ }).click();
    await expect.poll(() => full.evaluate((node: HTMLImageElement) => node.naturalWidth).catch(() => 0)).toBe(1400);
  }

  await expect.poll(() => savedBytes(page)).toBeGreaterThan(0);
  const feedSize = await savedBytes(page);
  const coldStart = Date.now();
  await openPhoto();
  const coldMs = Date.now() - coldStart;
  expect(chunks).toBeGreaterThan(0);
  const coldChunks = chunks;
  await expect.poll(() => savedBytes(page)).toBeGreaterThan(feedSize);
  captions.endStep('The first full-size view decrypted and saved the photo on this device.');

  await page.reload();
  await opened(page);
  await expect(pinned).toContainText('Encrypted photo cache benchmark');
  const warmChunksBefore = chunks;
  const warmStart = Date.now();
  await openPhoto();
  const warmMs = Date.now() - warmStart;
  const warmChunks = chunks - warmChunksBefore;
  console.info(JSON.stringify({ coldMs, warmMs, coldChunks, warmChunks }));
  expect(warmChunks).toBe(0);
  captions.endStep('After reload, the same full-size photo opens without downloading a media chunk.');
});
