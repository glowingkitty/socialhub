/**
 * Photos and videos in chats against the real server and the WASM core
 * (docs/specs/chat-media.md): the sender's device prepares the sizes and the core uploads each as
 * encrypted chunks; the recipient's bubble shows the thumbs, the viewer opens, and both download
 * the identical decrypted file. No request carries an image or video in plaintext.
 */
import { expect, test, type Page } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { proofCaptions } from './proof';
import { account, cliDevice, openAccount, signUp, type Account } from './backend';

const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  const sending = await openAccount(sender);
  await sending.getByText('Connections and sharing', { exact: true }).click();
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  const receiving = await openAccount(recipient);
  await receiving.getByText('Connections and sharing', { exact: true }).click();
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}

async function photo(page: Page, name: string, width: number, height: number) {
  const data = await page.evaluate(({ width, height }) => {
    const canvas = Object.assign(document.createElement('canvas'), { width, height });
    const c = canvas.getContext('2d')!;
    c.fillStyle = '#ae5136';
    c.fillRect(0, 0, width, height);
    c.fillStyle = '#f2dfd2';
    c.fillRect(width / 4, height / 4, width / 2, height / 2);
    return canvas.toDataURL('image/jpeg', 0.9).split(',')[1];
  }, { width, height });
  return { name, mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}

async function download(page: Page) {
  const viewer = page.getByRole('dialog', { name: 'Fullscreen chat media' });
  const pending = page.waitForEvent('download');
  await viewer.getByRole('button', { name: 'Download' }).click();
  const saved = await pending;
  return { name: saved.suggestedFilename(), bytes: await readFile((await saved.path())!) };
}

test('two accounts exchange photos and a video: thumbs, viewer, identical downloads, nothing in plaintext', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const alice = account('cmalice');
  const bob = account('cmbob');
  const other = await browser.newContext();
  try {
    const bobPage = await other.newPage();
    await signUp(page, alice);
    await signUp(bobPage, bob);
    for (const a of [alice, bob]) {
      const cli = cliDevice();
      await cli.login(a.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, bobPage, alice, bob);
    const bodies: Buffer[] = [];
    for (const p of [page, bobPage]) p.on('request', (req) => { const b = req.postDataBuffer(); if (b) bodies.push(b); });

    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(bob.username) }).click();
    await messages(page).waitFor();
    const files = [await photo(page, 'harbour.jpg', 1600, 1200), await photo(page, 'tower.jpg', 900, 1600),
      { name: 'clip.mp4', mimeType: 'video/mp4', buffer: await readFile(new URL('../fixtures/video/h264.mp4', import.meta.url)) }];
    await page.getByLabel('Choose an attachment').setInputFiles(files);
    await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Harbour walk');
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    // The sender sees the bubble at once with upload progress, then the sent message.
    const mine = messages(page).locator('.cm-grid[data-count="3"]').last();
    await expect(mine).toBeVisible({ timeout: 60_000 });
    await expect(messages(page).locator('.cm-upload')).toHaveCount(0, { timeout: 120_000 });
    captions.endStep('Alice sends two photos and a video; her device prepares and encrypts every size.');

    await bobPage.goto('/#chats');
    await bobPage.getByRole('button', { name: new RegExp(`^Open conversation with ${alice.username}`) }).first().click();
    const grid = messages(bobPage).locator('.cm-grid[data-count="3"]').last();
    await expect(grid).toBeVisible({ timeout: 30_000 });
    const size = async () => { const b = (await grid.boundingBox())!; return { width: b.width, height: b.height }; };
  const before = await size();
    await expect(grid.locator('.cm-tile[data-state="ready"]')).toHaveCount(3, { timeout: 60_000 });
    expect(await size()).toEqual(before);
    await expect(grid.locator('.cm-duration')).toBeVisible();
    await expect(messages(bobPage).getByText('Harbour walk')).toBeVisible();
    captions.endStep('Bob sees the thumbnails at their final size, the video with its duration.');

    await grid.getByRole('button', { name: /^Open photo 1 of 3/ }).click();
    const viewer = bobPage.getByRole('dialog', { name: 'Fullscreen chat media' });
    await expect(viewer.getByText(/1 of 3/)).toBeVisible();
    await viewer.getByRole('button', { name: 'Next media' }).click();
    await expect(viewer.getByText(/2 of 3/)).toBeVisible();
    await viewer.getByRole('button', { name: 'Previous media' }).click();
    const bobs = await download(bobPage);
    expect(bobs.name).toBe('harbour.jpg');
    expect(bobs.bytes.subarray(0, 2)).toEqual(Buffer.from([0xff, 0xd8]));
    await bobPage.keyboard.press('Escape');
    captions.endStep('Bob opens the viewer, swipes, and downloads the decrypted photo.');

    await messages(page).locator('.cm-grid[data-count="3"]').last().getByRole('button', { name: /^Open photo 1 of 3/ }).click();
    const alices = await download(page);
    expect(alices.bytes.equals(bobs.bytes)).toBe(true);

    // Nothing that went to the server is a JPEG or an MP4 in the clear.
    for (const body of bodies) {
      // Long markers, so random ciphertext can't match by chance: the JFIF header of a canvas
      // JPEG and the MP4 brands.
      expect(body.includes(Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46])), 'a plaintext JPEG reached the server').toBe(false);
      for (const brand of ['ftypiso', 'ftypmp4', 'ftypavc']) expect(body.includes(Buffer.from(brand)), 'a plaintext MP4 reached the server').toBe(false);
      expect(body.includes(Buffer.from('harbour.jpg')), 'a file name reached the server').toBe(false);
    }
    await captions.save();
  } finally {
    await other.close();
  }
});
