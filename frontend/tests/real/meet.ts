import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { expect, type Browser, type Page } from '@playwright/test';
import { prepareZXingModule, readBarcodes } from 'zxing-wasm/reader';
import { acceptProfileSheet, opened } from './backend';

/** A guest who just met Lena, Ravi and Elif; returns the sheet that offers Plus. */
export async function meetThree(page: Page, browser: Browser) {
  const wasm = readFileSync(createRequire(import.meta.url).resolve('zxing-wasm/reader/zxing_reader.wasm'));
  await prepareZXingModule({ overrides: { wasmBinary: wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength) as ArrayBuffer }, fireImmediately: true });
  const offer = page.getByRole('dialog', { name: /^Keep .* safe$/ });
  for (const [index, name] of ['Lena Berg', 'Ravi Nair', 'Elif Kaya'].entries()) {
    const friend = await browser.newContext();
    try {
      const f = await friend.newPage();
      await f.goto('/#people');
      await opened(f);
      await f.getByRole('button', { name: 'Share your profile' }).first().click();
      await acceptProfileSheet(f, name);
      const qr = f.getByRole('img', { name: 'Your SocialHub connection QR code' });
      await expect(qr).toBeVisible({ timeout: 30_000 });
      await expect(offer).toHaveCount(0);
      const code = await readBarcodes(new Blob([Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64')], { type: 'image/png' }), { formats: ['QRCode'] });
      await page.goto('about:blank');
      await page.goto(code[0].text);
      if (!index) await acceptProfileSheet(page, 'Robin Guest');
      await page.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click({ timeout: 90_000 });
      // Their name comes from their own device, so it stays open until it is here.
      await page.goto('/#people');
      await expect(page.getByRole('button', { name: `View ${name}'s profile` }).first()).toBeAttached({ timeout: 90_000 });
    } finally { await friend.close(); }
  }
  await page.goto('/#people');
  await expect(offer).toBeVisible({ timeout: 60_000 });
  await expect(offer).toHaveAccessibleName(/^Keep (?=.*Lena)(?=.*Ravi)(?=.*Elif).* safe$/);
  return offer;
}
