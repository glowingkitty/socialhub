import { expect, test } from '@playwright/test';
import { readBarcodes } from 'zxing-wasm/reader';

test('bare share panel has a scannable QR and keyboard-selectable recipients', async ({ page, viewport }) => {
  await page.goto(`/dev/preview/PostShare?chrome=0&theme=dark&width=${viewport!.width}`);
  const share = page.getByRole('region', { name: 'Share post' });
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
  const qr = share.getByRole('img', { name: 'QR code for this post' });
  expect((await qr.boundingBox())!.width).toBeGreaterThanOrEqual(190);
  const [result] = await readBarcodes(await qr.screenshot(), { formats: ['QRCode'] });
  expect(result?.text).toBe(await share.getByRole('textbox', { name: 'Post link' }).inputValue());
});
