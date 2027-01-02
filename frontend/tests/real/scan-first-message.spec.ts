// After scanning a code without an account (owner, 1 Jan 2027): the profile opens and nothing is
// asked; the first message introduces them ("Introduce yourself"), connects and goes out. Closing
// loses nothing. The server never gets their name or picture readable.
import { expect, test, type Page } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { prepareZXingModule, readBarcodes } from 'zxing-wasm/reader';
import { account, drawnPicture, opened, skipProfilePhotos, startSignUp } from './backend';
import { mockPrivatePhotoChecker } from './profile-photo-fixture';


test('scan, profile, write, introduce yourself, connected: nothing is asked before the first message @engines', async ({ browser }, info) => {
  test.setTimeout(300_000);
  const context = await browser.newContext();
  const guest = await browser.newContext({ viewport: { width: 390, height: 844 } });
  try {
    const a = await context.newPage();
    await startSignUp(a, account('firstmsg'));
    await skipProfilePhotos(a, 'Lena Firstmsg');
    await a.goto('/#people');
    await opened(a);
    await a.getByRole('button', { name: 'Share your profile' }).first().click();
    const qr = a.getByRole('img', { name: 'Your SocialHub connection QR code' });
    await expect(qr).toBeVisible({ timeout: 30_000 });
    const wasm = readFileSync(createRequire(import.meta.url).resolve('zxing-wasm/reader/zxing_reader.wasm'));
    await prepareZXingModule({ overrides: { wasmBinary: wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength) as ArrayBuffer }, fireImmediately: true });
    const link = (await readBarcodes(new Blob([Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64')], { type: 'image/png' }), { formats: ['QRCode'] }))[0].text;

    const b = await guest.newPage();
    await mockPrivatePhotoChecker(guest);
    const sent: string[] = [];
    b.on('request', (request) => { const body = request.postData(); if (body) sent.push(body); });
    const sheet = (page: Page) => page.getByRole('dialog', { name: 'Introduce yourself' });
    const asked = (page: Page) => page.getByRole('dialog', { name: /Your profile|Updated terms|Introduce yourself|Where did you meet/ });
    const field = (page: Page) => page.getByRole('textbox', { name: 'Message', exact: true });
    const lena = (page: Page) => page.getByRole('heading', { name: 'Lena Firstmsg' }).first();
    const toChat = async () => {
      await b.getByRole('region', { name: /details$/ }).getByRole('button', { name: 'Message', exact: true }).click();
      await expect(field(b)).toBeVisible({ timeout: 30_000 });
    };
    await b.goto(link);
    await expect(lena(b)).toBeVisible({ timeout: 60_000 });
    await expect(b.getByRole('region', { name: /details$/ }).getByRole('button', { name: 'Message', exact: true })).toBeVisible();
    await b.waitForTimeout(600); // the picture only: the page has slid in
    await b.screenshot({ path: info.outputPath('1-profile.png') });
    await expect(b.getByRole('region', { name: /details$/ }).getByRole('button', { name: /Upload|phone number/ }), 'nothing to edit').toHaveCount(0);
    // Their posts, not an invitation to SocialHub: they are on it.
    await b.getByRole('tab', { name: 'Posts' }).click();
    await expect(b.getByRole('tabpanel').or(b.getByRole('region', { name: /details$/ })).getByText(/Invite/)).toHaveCount(0);
    await expect(b.getByText('No posts to show yet.')).toBeVisible();
    await b.screenshot({ path: info.outputPath('1b-posts.png') });
    await b.getByRole('tab', { name: 'About me' }).click();
    await toChat();
    await expect(asked(b)).toHaveCount(0);
    await field(b).fill('Hello from the scan');
    await b.screenshot({ path: info.outputPath('2-chat.png') });
    await b.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(sheet(b)).toBeVisible();
    await sheet(b).getByRole('button', { name: 'Close', exact: true }).click();
    await expect(field(b), 'the text stays').toHaveValue('Hello from the scan');

    // Reloading goes on with the same scan.
    await b.reload();
    await expect(lena(b)).toBeVisible({ timeout: 60_000 });
    await toChat();
    await field(b).fill('Hello from the scan');
    await b.getByRole('button', { name: 'Send', exact: true }).click();
    await sheet(b).locator('input[type=file]').setInputFiles(await drawnPicture(b));
    await expect(sheet(b).getByRole('img', { name: 'Your picture' })).toBeVisible({ timeout: 30_000 });
    await sheet(b).getByLabel('What do people call you?').fill('Robin Firstmsg');
    await sheet(b).getByRole('checkbox').check();
    await b.screenshot({ path: info.outputPath('3-sheet.png') });
    await sheet(b).getByRole('button', { name: 'Send to Lena' }).click();
    await expect(sheet(b)).toHaveCount(0);
    const bubble = (page: Page) => page.locator('[data-component=MessageBubble]').filter({ hasText: 'Hello from the scan' }).first();
    await expect(bubble(b)).toBeVisible({ timeout: 60_000 });
    await expect(b.getByRole('region', { name: 'Conversation with Lena Firstmsg' }), 'her name, not her username').toBeVisible();
    await b.screenshot({ path: info.outputPath('4-sent.png') });

    const close = a.getByRole('button', { name: 'Close share profile' });
    if (await close.isVisible()) await close.click();
    await a.getByRole('navigation', { name: 'Main navigation' }).getByRole('link', { name: 'Chats' }).click();
    await a.getByRole('button', { name: /^Open conversation with Robin Firstmsg/ }).click({ timeout: 90_000 });
    await expect(bubble(a)).toBeVisible({ timeout: 60_000 });
    // Robin has no account: the picture comes out of their encrypted profile.
    await expect(a.getByRole('region', { name: 'Conversation with Robin Firstmsg' }).locator('img[src^="blob:"]').first()).toBeVisible({ timeout: 60_000 });
    await a.waitForTimeout(600); // the picture only
    await a.screenshot({ path: info.outputPath('5-lena.png') });
    expect(sent.some((body) => body.includes('Robin Firstmsg') || body.includes('Hello from the scan')), 'name and text never leave readable').toBe(false);
    expect(sent.length).toBeGreaterThan(0);
    expect(sent.some((body) => body.includes('/9j/4AAQSkZJRg')), 'nor the picture').toBe(false);
  } finally { await context.close(); await guest.close(); }
});
