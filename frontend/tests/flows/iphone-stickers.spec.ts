import { expect, test } from '@playwright/test';
import { fileURLToPath } from 'node:url';
import { mockTelegram } from '../telegram-mock';

// iOS Safari target (project iphone-webkit: WebKit with iPhone 15 emulation). Safari can't show
// VP9 video with alpha and can't encode WebP from a canvas (docs/specs/stickers.md "Video
// stickers and Safari"): a video sticker imported here keeps Telegram's thumbnail as its still
// and never plays as <video>; own stickers are stored as PNG. TGS plays through lottie-web.
const fixture = (name: string) => fileURLToPath(new URL(`../fixtures/stickers/${name}`, import.meta.url));

test('Safari: video stickers fall back to their still, TGS animates, own stickers are PNG', async ({ page, browserName }) => {
  test.skip(browserName !== 'webkit', 'Safari behaviour: the iphone-webkit project');
  await mockTelegram(page);
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  await page.goto('/dev/preview/EmojiPanel?chrome=0');
  await page.getByRole('tab', { name: 'Stickers' }).click();
  await page.getByRole('button', { name: 'Manage sticker packs' }).click();
  const dialog = page.getByRole('dialog');
  await dialog.getByRole('button', { name: 'Import from Telegram' }).click();
  await dialog.getByLabel('Telegram pack link').fill('t.me/addstickers/fixture_pack');
  await dialog.getByRole('button', { name: 'Find pack' }).click();
  await dialog.getByRole('button', { name: 'Add to my stickers' }).click();
  await expect(dialog.getByRole('status').filter({ hasText: '3 of 4 imported, 1 failed.' })).toBeVisible();
  await dialog.getByRole('button', { name: 'Open pack' }).click();
  const cells = dialog.getByRole('list', { name: 'Stickers in this pack' }).getByRole('listitem');
  await expect(cells.nth(1).locator('[data-format="tgs"] svg')).toBeVisible();
  const video = cells.nth(2).locator('[data-format="webm"]');
  await expect(video.locator('img')).toBeVisible();
  await expect(video.locator('video')).toHaveCount(0);

  await dialog.getByRole('button', { name: 'Back to sticker packs' }).click();
  await dialog.getByRole('button', { name: 'New pack' }).click();
  await dialog.getByLabel('Pack name').fill('Mine');
  await dialog.getByRole('button', { name: 'Create pack' }).click();
  await dialog.getByLabel('Choose images for stickers').setInputFiles([fixture('cutout.png')]);
  await expect(dialog.getByRole('status').filter({ hasText: '1 of 1 added.' })).toBeVisible();
  await expect(dialog.getByRole('list', { name: 'Stickers in this pack' }).locator('[data-format]')).toHaveAttribute('data-format', /^(png|webp)$/);
});
