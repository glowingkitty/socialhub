// Someone without an account scans a code and closes "Introduce yourself" (Marco, 1 Jan 2027): they keep the
// person they scanned and their text, and scanning again works: the same code, the next one, and in the new tab a phone's camera opens.
import { expect, test, type Page } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { prepareZXingModule, readBarcodes } from 'zxing-wasm/reader';
import { account, drawnPicture, opened, skipProfilePhotos, startSignUp } from './backend';
import { mockPrivatePhotoChecker } from './profile-photo-fixture';

test('closing "Introduce yourself" loses nothing; scanning again works, also in a new tab @engines', async ({ browser }, info) => {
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

    const details = (page: Page) => page.getByRole('region', { name: /details$/ });
    const field = (page: Page) => page.getByRole('textbox', { name: 'Message', exact: true });
    const sheet = (page: Page) => page.getByRole('dialog', { name: 'Introduce yourself' });
    // The profile, ready to write to, and nothing asked.
    const scan = async (page: Page, text: string, shot: string) => {
      await page.goto(text);
      await expect(details(page).getByRole('heading', { name: 'Lena Notnow' }).first()).toBeVisible({ timeout: 60_000 });
      await expect(details(page).getByRole('button', { name: 'Message', exact: true })).toBeVisible();
      await expect(page.getByRole('dialog')).toHaveCount(0);
      expect(await page.getByRole('alert').allInnerTexts()).toEqual([]);
      await page.screenshot({ path: info.outputPath(`${shot}.png`) });
    };
    const write = async (page: Page) => {
      await details(page).getByRole('button', { name: 'Message', exact: true }).click();
      await field(page).fill('Hello again');
      await page.getByRole('button', { name: 'Send', exact: true }).click();
      await expect(sheet(page)).toBeVisible();
    };
    const b = await guest.newPage();
    const first = await link();
    await scan(b, first, 'first');
    await write(b);
    await sheet(b).getByRole('button', { name: 'Close', exact: true }).click();
    await expect(field(b)).toHaveValue('Hello again');
    // In People they are first, with what is still to do; the text is there after a reload too.
    await b.reload();
    await expect(details(b).getByRole('button', { name: 'Message', exact: true })).toBeVisible({ timeout: 30_000 });
    await details(b).getByRole('button', { name: 'Message', exact: true }).click();
    await expect(field(b)).toHaveValue('Hello again');
    await expect(b.getByRole('region', { name: 'Conversation with Lena Notnow' }).getByText('You just met')).toBeVisible();
    await b.goto('/#people');
    await expect(b.getByRole('heading', { name: 'You recently met' })).toBeVisible();
    await expect(b.getByText('Message not sent yet')).toBeVisible();
    await b.getByText('Message not sent yet').scrollIntoViewIfNeeded();
    await b.screenshot({ path: info.outputPath('people.png') });
    await b.getByRole('button', { name: "View Lena Notnow's profile" }).click();
    await expect(details(b).getByRole('heading', { name: 'Lena Notnow' }).first()).toBeVisible({ timeout: 30_000 });
    // The very same code again, in the new tab a phone's camera opens while the first one is still there.
    const c = await guest.newPage();
    await scan(c, first, 'same-code-new-tab');
    // Calling first asks the same, named after the call; closing it calls nobody.
    await details(c).getByRole('button', { name: /^Call/ }).first().click();
    await expect(sheet(c).getByRole('button', { name: 'Call Lena' })).toBeVisible();
    await c.screenshot({ path: info.outputPath('call-sheet.png') });
    await sheet(c).getByRole('button', { name: 'Close', exact: true }).click();
    await expect(c.getByRole('dialog')).toHaveCount(0);
    const d = await guest.newPage();
    await scan(d, await link(), 'next-code');
    await mockPrivatePhotoChecker(guest);
    await write(d);
    await sheet(d).locator('input[type=file]').setInputFiles(await drawnPicture(d));
    await expect(sheet(d).getByRole('img', { name: 'Your picture' })).toBeVisible({ timeout: 30_000 });
    await sheet(d).getByLabel('What do people call you?').fill('Robin Notnow');
    await sheet(d).getByRole('checkbox').check();
    await sheet(d).getByRole('button', { name: 'Send to Lena' }).click();
    await expect(d.locator('[data-component=MessageBubble]').filter({ hasText: 'Hello again' }).first()).toBeVisible({ timeout: 90_000 });
  } finally { await context.close(); await guest.close(); }
});
