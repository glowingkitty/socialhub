import { expect, test } from '@playwright/test';
import { readBarcodes } from 'zxing-wasm/reader';
import { preview } from '../helpers';
import { expectBackdrop, inNewLook } from '../refined';

test('the share sheet is a bottom sheet with the QR of the short link, a typeable link row and recipients', async ({ page }) => {
  await preview(page, 'ShareSheet');
  const sheet = page.getByRole('dialog', { name: 'Share space' });
  await expect(sheet).toBeVisible();
  await expect(sheet).toHaveClass(/bottom-sheet/);
  // Pinned to the bottom edge, over a blurred backdrop, with a close button.
  const box = (await sheet.boundingBox())!;
  const viewport = page.viewportSize()!;
  // On a wide window the refined design lets the sheet float a little above the edge.
  const gap = viewport.height - box.y - box.height;
  expect(gap).toBeGreaterThanOrEqual(-1);
  expect(gap).toBeLessThanOrEqual(viewport.width >= 700 && await inNewLook(page) ? 24 : 1);
  await expectBackdrop(sheet);
  await expect(sheet.getByRole('button', { name: 'Close sharing' })).toBeVisible();
  // The link is shown without its scheme and copied in full.
  const link = sheet.getByRole('textbox', { name: 'space link' });
  await expect(link).toHaveValue('socialhub.example.org/s/xhain');
  const qr = sheet.getByRole('button', { name: 'QR code for this link' });
  expect((await qr.boundingBox())!.width).toBeGreaterThanOrEqual(120);
  const [code] = await readBarcodes(await qr.screenshot(), { formats: ['QRCode'] });
  expect(code?.text).toBe('https://socialhub.example.org/s/xhain');
  // Recent contacts and groups, selectable from the keyboard.
  await expect(sheet.getByRole('group', { name: 'Recent contacts and groups' })).toBeVisible();
  const send = sheet.getByRole('button', { name: 'Send', exact: true });
  await expect(send).toBeDisabled();
  await sheet.getByRole('group', { name: 'Recent contacts and groups' }).getByRole('button').first().click();
  await expect(send).toBeEnabled();
  // Repost and Quote only exist for posts.
  await expect(sheet.getByRole('button', { name: 'Repost', exact: true })).toHaveCount(0);
  await expect(sheet.getByRole('button', { name: 'Quote', exact: true })).toHaveCount(0);
  await sheet.getByRole('button', { name: 'Close sharing' }).click();
  await expect(sheet).toHaveCount(0);
});

test('only a post share sheet offers Repost and Quote; a pending link says so', async ({ page }) => {
  await preview(page, 'ShareSheet', 'post');
  const sheet = page.getByRole('dialog', { name: 'Share post' });
  await expect(sheet.getByRole('button', { name: 'Repost', exact: true })).toBeVisible();
  await expect(sheet.getByRole('button', { name: 'Quote', exact: true })).toBeVisible();
  await preview(page, 'ShareSheet', 'pending');
  await expect(page.getByRole('dialog', { name: 'Share space' }).getByRole('status')).toHaveText('Making the short link…');
  await preview(page, 'ShareSheet', 'failed');
  await expect(page.getByRole('dialog', { name: 'Share space' }).getByRole('alert')).toBeVisible();
});
