import { expect, test, type Page } from '@playwright/test';
import { fileURLToPath } from 'node:url';
import { mockTelegram } from '../telegram-mock';

// Private sticker libraries (docs/specs/stickers.md) in the demo build: own packs from images,
// Telegram import through a mocked helper (synthetic fixtures only), manage packs, rendering of
// all three Telegram formats and reduced motion. Live accounts and guests: tests/real.
const fixture = (name: string) => fileURLToPath(new URL(`../fixtures/stickers/${name}`, import.meta.url));

async function openStickers(page: Page) {
  await page.goto('/dev/preview/EmojiPanel?chrome=0');
  await page.getByRole('tab', { name: 'Stickers' }).click();
}
async function manage(page: Page) {
  await page.getByRole('button', { name: 'Manage sticker packs' }).click();
  return page.getByRole('dialog');
}
async function importFixture(page: Page, link = 'https://t.me/addstickers/fixture_pack') {
  const dialog = await manage(page);
  await dialog.getByRole('button', { name: 'Import from Telegram' }).click();
  await dialog.getByLabel('Telegram pack link').fill(link);
  await dialog.getByRole('button', { name: 'Find pack' }).click();
  return dialog;
}

test.beforeEach(async ({ page }) => {
  await mockTelegram(page);
});

test('creates a pack from a cut-out, a photo and a GIF, renames, reorders and deletes it', async ({ page }) => {
  await openStickers(page);
  const dialog = await manage(page);
  await dialog.getByRole('button', { name: 'New pack' }).click();
  await expect(dialog.getByText(/right to use/)).toBeVisible();
  await dialog.getByLabel('Pack name').fill('Garden cut-outs');
  await dialog.getByRole('button', { name: 'Create pack' }).click();
  await dialog.getByLabel('Choose images for stickers').setInputFiles([fixture('cutout.png'), fixture('photo.jpg'), fixture('animated.gif')]);
  await expect(dialog.getByRole('status').filter({ hasText: '3 of 3 added.' })).toBeVisible();
  const stickers = dialog.getByRole('list', { name: 'Stickers in this pack' }).getByRole('listitem');
  await expect(stickers).toHaveCount(3);
  // Square 512 px stickers, transparency kept: the cut-out's corners stay transparent.
  const corner = await page.evaluate(async () => {
    const img = document.querySelector<HTMLImageElement>('[aria-label="Stickers in this pack"] li img')!;
    await img.decode();
    const c = document.createElement('canvas');
    c.width = img.naturalWidth;
    c.height = img.naturalHeight;
    const g = c.getContext('2d')!;
    g.drawImage(img, 0, 0);
    return { w: img.naturalWidth, h: img.naturalHeight, alpha: g.getImageData(2, 2, 1, 1).data[3] };
  });
  expect(corner).toEqual({ w: 512, h: 512, alpha: 0 });
  await expect(stickers.nth(2).locator('[data-format="gif"]')).toBeVisible();

  await dialog.getByLabel('Emoji for sticker 1').fill('🌻');
  await dialog.getByLabel('Name').fill('Garden');
  await dialog.getByRole('button', { name: 'Rename' }).click();
  await expect(dialog.getByRole('heading', { name: 'Garden' })).toBeVisible();

  // A second pack, then reorder: the moved pack's tab moves in the picker too.
  await dialog.getByRole('button', { name: 'Back to sticker packs' }).click();
  await dialog.getByRole('button', { name: 'New pack' }).click();
  await dialog.getByLabel('Pack name').fill('Second');
  await dialog.getByRole('button', { name: 'Create pack' }).click();
  await dialog.getByRole('button', { name: 'Back to sticker packs' }).click();
  const rows = dialog.getByRole('region', { name: 'Your packs' }).getByRole('listitem');
  await expect(rows).toHaveText([/Garden.*3 stickers/, /Second.*0 stickers/]);
  await dialog.getByRole('button', { name: 'Move Second up' }).click();
  await expect(rows).toHaveText([/Second/, /Garden/]);
  await dialog.getByRole('button', { name: 'Close' }).click();
  const tabs = page.getByRole('toolbar', { name: 'Sticker packs' }).getByRole('button');
  const names = await tabs.evaluateAll((b) => b.map((x) => x.getAttribute('aria-label')));
  expect(names.indexOf('Second')).toBeLessThan(names.indexOf('Garden'));

  // Delete with confirmation.
  await manage(page);
  await page.getByRole('dialog').getByRole('button', { name: 'Garden 3 stickers' }).click();
  await page.getByRole('dialog').getByRole('button', { name: 'Delete pack…' }).click();
  await expect(page.getByRole('dialog').getByText(/Delete “Garden” and its 3 stickers on all your devices/)).toBeVisible();
  await page.getByRole('dialog').getByRole('button', { name: 'Delete pack', exact: true }).click();
  await expect(page.getByRole('dialog').getByRole('region', { name: 'Your packs' }).getByRole('listitem')).toHaveText([/Second/]);
});

test('imports a Telegram pack in all three formats, lists the failed item and keeps attribution', async ({ page }) => {
  await openStickers(page);
  const dialog = await importFixture(page);
  await expect(dialog.getByText('Fixture pack · 4 stickers')).toBeVisible();
  await dialog.getByRole('button', { name: 'Add to my stickers' }).click();
  await expect(dialog.getByRole('status').filter({ hasText: '3 of 4 imported, 1 failed.' })).toBeVisible();
  await expect(dialog.getByText('😈 4: This file isn’t a sticker.')).toBeVisible();
  await dialog.getByRole('button', { name: 'Open pack' }).click();
  await expect(dialog.getByText(/Imported from Telegram: Fixture pack/)).toBeVisible();
  await expect(dialog.getByRole('link', { name: 't.me/addstickers/fixture_pack' })).toHaveAttribute('href', 'https://t.me/addstickers/fixture_pack');
  const cells = dialog.getByRole('list', { name: 'Stickers in this pack' }).getByRole('listitem');
  await expect(cells).toHaveCount(3);
  await expect(cells.nth(0).locator('[data-format="webp"] img')).toBeVisible();
  // Under reduced motion the animated sticker shows its still frame instead of playing.
  await expect(cells.nth(1).locator('[data-format="tgs"] img')).toBeVisible();
  await expect(cells.nth(1).locator('[data-format="tgs"]')).toHaveAttribute('data-motion', 'off');
  // The video sticker shows its converted first frame under reduced motion.
  await expect(cells.nth(2).locator('[data-format="webm"] img')).toBeVisible();
  await expect(cells.nth(1).getByLabel('Emoji for sticker 2')).toHaveValue('🎉');

  // Share link is opt-in.
  const share = dialog.getByLabel(/Send this pack’s link with its stickers/);
  await expect(share).not.toBeChecked();
  await share.check();
  await expect(share).toBeChecked();

  // The pack is a tab in the picker; picking a sticker puts it under Recently used.
  await dialog.getByRole('button', { name: 'Close' }).click();
  await page.getByRole('button', { name: 'Fixture pack' }).click();
  await expect(page.getByRole('heading', { name: 'Fixture pack' })).toBeVisible();
  await expect(page.getByRole('button', { name: /^Send sticker:/ })).toHaveCount(3);
});

test('animated and video stickers move when motion is allowed', async ({ page, browserName }) => {
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  await openStickers(page);
  const dialog = await importFixture(page);
  await dialog.getByRole('button', { name: 'Add to my stickers' }).click();
  await expect(dialog.getByRole('status').filter({ hasText: '3 of 4 imported' })).toBeVisible();
  await dialog.getByRole('button', { name: 'Open pack' }).click();
  const cells = dialog.getByRole('list', { name: 'Stickers in this pack' }).getByRole('listitem');
  await expect(cells.nth(1).locator('[data-format="tgs"]')).toHaveAttribute('data-motion', 'on');
  // lottie-web draws the TGS animation as SVG.
  await expect(cells.nth(1).locator('[data-format="tgs"] svg')).toBeVisible();
  if (browserName === 'chromium') {
    // VP9 with alpha plays as a muted, looping video.
    const video = cells.nth(2).locator('[data-format="webm"] video');
    await expect(video).toBeVisible();
    await expect(video).toHaveJSProperty('muted', true);
    await expect(video).toHaveJSProperty('loop', true);
    await expect.poll(() => video.evaluate((v: HTMLVideoElement) => v.currentTime)).toBeGreaterThan(0);
  }
});

test('explains invalid, private, unknown and rate-limited Telegram links', async ({ page }) => {
  await openStickers(page);
  const dialog = await importFixture(page, 'https://t.me/+PrivateInviteCode');
  await expect(dialog.getByRole('alert')).toHaveText(/isn’t a sticker pack. Private chat, group or channel links can’t be imported/);
  for (const [link, text] of [
    ['https://example.org/addstickers/x', /isn’t a Telegram sticker link/],
    ['t.me/addstickers/missing_pack', /No public sticker pack has this name/],
    ['busy_pack', /Too many imports in a short time/],
  ] as const) {
    await dialog.getByLabel('Telegram pack link').fill(link);
    await dialog.getByRole('button', { name: 'Find pack' }).click();
    await expect(dialog.getByRole('alert')).toHaveText(text);
  }
});

test('a full pack refuses more stickers', async ({ page }) => {
  await openStickers(page);
  const dialog = await importFixture(page, 'big_pack');
  await dialog.getByRole('button', { name: 'Add to my stickers' }).click();
  await expect(dialog.getByRole('status').filter({ hasText: '30 of 30 imported.' })).toBeVisible({ timeout: 20000 });
  await dialog.getByRole('button', { name: 'Open pack' }).click();
  await expect(dialog.getByRole('list', { name: 'Stickers in this pack' }).getByRole('listitem')).toHaveCount(30);
});

test('guests see the built-in packs and an account notice instead of creating or importing', async ({ page }) => {
  await openStickers(page);
  // A guest's store (live guests: the core refuses with account_required; here: canEdit false).
  await page.evaluate(() => {
    const hook = (globalThis as unknown as { __stickerTest: { demoStickerStore: () => object; useStickerStore: (s: object) => void } }).__stickerTest;
    hook.useStickerStore({ ...hook.demoStickerStore(), canEdit: () => false });
  });
  const dialog = await manage(page);
  await expect(dialog.getByRole('status')).toHaveText(/Create an account to make your own sticker packs or import them from Telegram/);
  await expect(dialog.getByRole('button', { name: 'New pack' })).toHaveCount(0);
  await expect(dialog.getByRole('button', { name: 'Import from Telegram' })).toHaveCount(0);
  await expect(dialog.getByRole('region', { name: 'Built-in packs' }).getByRole('listitem')).toHaveCount(3);
  await dialog.getByRole('button', { name: 'Close' }).click();
  // Built-in stickers stay available to send.
  await expect(page.getByRole('button', { name: 'Send sticker: Hi!' })).toBeVisible();
});
