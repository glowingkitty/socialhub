import { expect, test } from '@playwright/test';
import { readBarcodes } from 'zxing-wasm/reader';

test('bare share panel has a scannable QR and keyboard-selectable recipients', async ({ page, viewport }) => {
  await page.goto(`/dev/preview/PostShare?chrome=0&theme=dark&width=${viewport!.width}`);
  const share = page.getByRole('dialog', { name: 'Share post' });
  await expect(page.locator('.preview-toolbar')).toHaveCount(0);
  const send = share.getByRole('button', { name: 'Send', exact: true });
  await expect(send).toBeDisabled();
  const group = share.getByRole('button', { name: 'Friday Makers, group' });
  await group.focus();
  await page.keyboard.press('Enter');
  await expect(group).toHaveAttribute('aria-pressed', 'true');
  await expect(send).toBeEnabled();
  await page.keyboard.press('Space');
  await expect(send).toBeDisabled();
  const qr = share.getByRole('button', { name: 'QR code for this post' });
  expect((await qr.boundingBox())!.width).toBeGreaterThanOrEqual(72);
  const [result] = await readBarcodes(await qr.screenshot(), { formats: ['QRCode'] });
  expect(result?.text).toBe(new URL(page.url()).protocol + '//' + await share.getByRole('textbox', { name: 'Post link' }).inputValue());
});

test('fullscreen sharing and reporting use the existing post controls', async ({ page }) => {
  await page.goto('/dev/preview/PostMediaViewer?chrome=0&variant=portrait');
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  const share = viewer.getByRole('button', { name: 'Share', exact: true });
  await expect(share).toHaveText('');
  await share.click();
  const sheet = page.getByRole('dialog', { name: 'Share post' });
  await expect(sheet).toHaveClass(/bottom-sheet/);
  const qr = sheet.getByRole('button', { name: 'QR code for this post' });
  await expect(qr).toBeInViewport({ ratio: 1 });
  await qr.click();
  const enlarged = page.getByRole('dialog', { name: 'QR code for this post' });
  await expect(enlarged).toBeVisible();
  await enlarged.getByRole('button', { name: 'Close' }).click();
  await expect(enlarged).toHaveCount(0);
  await sheet.getByRole('button', { name: 'Close sharing' }).click();
  await viewer.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Report post' }).click();
  await expect(page.getByRole('dialog', { name: 'Report post' })).toBeVisible();
});
