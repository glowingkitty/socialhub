// Someone without an account scans a code and closes the name step (Marco, 1 Jan 2027): they see the
// person they scanned, and scanning again works: the same code, the next one, and in the new tab a phone's camera opens.
import { expect, test, type Page } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { prepareZXingModule, readBarcodes } from 'zxing-wasm/reader';
import { acceptProfileSheet, account, opened, skipProfilePhotos, startSignUp } from './backend';

test('closing the name step shows the scanned profile; scanning again works, also in a new tab @engines', async ({ browser }, info) => {
  test.setTimeout(300_000);
  const context = await browser.newContext();
  const guest = await browser.newContext({ viewport: { width: 390, height: 844 } });
  try {
    const a = await context.newPage();
    await startSignUp(a, account('notnow'));
    await skipProfilePhotos(a, 'Lena Notnow');
    await a.goto('/#people');
    await opened(a);
    await a.getByRole('button', { name: 'Share your profile' }).first().click();
    const qr = a.getByRole('img', { name: 'Your SocialHub connection QR code' });
    await expect(qr).toBeVisible({ timeout: 30_000 });
    const wasm = readFileSync(createRequire(import.meta.url).resolve('zxing-wasm/reader/zxing_reader.wasm'));
    await prepareZXingModule({ overrides: { wasmBinary: wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength) as ArrayBuffer }, fireImmediately: true });
    const link = async () => (await readBarcodes(new Blob([Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64')], { type: 'image/png' }), { formats: ['QRCode'] }))[0].text;

    const sheet = (page: Page) => page.getByRole('dialog', { name: /Your profile|Updated terms/ });
    const lena = (page: Page) => page.getByRole('heading', { name: 'Lena Notnow' }).first();
    const scan = async (page: Page, text: string) => {
      await page.goto(text);
      await expect(sheet(page).or(page.getByRole('alert')).first()).toBeVisible({ timeout: 60_000 });
      expect(await page.getByRole('alert').allInnerTexts()).toEqual([]);
    };
    const notNow = async (page: Page, shot: string) => {
      await sheet(page).getByRole('button', { name: 'Not now', exact: true }).click();
      await expect(sheet(page)).toHaveCount(0);
      await expect(lena(page)).toBeVisible({ timeout: 15_000 });
      await page.screenshot({ path: info.outputPath(`${shot}.png`) });
    };
    const b = await guest.newPage();
    const first = await link();
    await scan(b, first);
    await notNow(b, 'closed');
    await b.reload();
    await expect(lena(b)).toBeVisible({ timeout: 30_000 });
    // The very same code again, in the new tab a phone's camera opens while the first one is still there.
    const c = await guest.newPage();
    await scan(c, first);
    await notNow(c, 'same-code-new-tab');
    const d = await guest.newPage();
    await scan(d, await link());
    await acceptProfileSheet(d, 'Robin Notnow');
    await expect(d.getByRole('dialog', { name: 'Where did you meet?' })).toBeVisible({ timeout: 90_000 });
  } finally { await context.close(); await guest.close(); }
});
