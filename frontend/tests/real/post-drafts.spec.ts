import { expect, test, type Locator, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { isRefined, openDrafts as openDraftList, openPostAttachmentChooser } from '../post-composer';
import { account, cliDevice, logIn, signUp } from './backend';
import { proofCaptions } from './proof';

/** A plain drawn photo (no metadata), made in the page. */
async function drawn(page: Page, colour: string) {
  const data = await page.evaluate((fill) => {
    const canvas = document.createElement('canvas');
    canvas.width = 640;
    canvas.height = 480;
    const g = canvas.getContext('2d')!;
    g.fillStyle = fill;
    g.fillRect(0, 0, 640, 480);
    g.fillStyle = '#ffffff';
    g.beginPath();
    g.arc(320, 240, 90, 0, Math.PI * 2);
    g.fill();
    return canvas.toDataURL('image/jpeg', 0.9).split(',')[1];
  }, colour);
  return Buffer.from(data, 'base64');
}

const composerOf = (page: Page) => page.getByRole('form', { name: 'Create a post' });

async function openComposer(page: Page) {
  await page.goto('/#posts');
  await page.getByRole('button', { name: 'Create post', exact: true }).click();
  return composerOf(page);
}

async function openDrafts(_page: Page, composer: Locator) {
  return openDraftList(composer);
}

/** The drafts list until it shows `text` (each look opens the list afresh). */
async function draftListed(page: Page, composer: Locator, text: string, present = true) {
  await expect(async () => {
    const sheet = await openDrafts(page, composer);
    await expect(sheet.getByText('End-to-end encrypted and synced to your devices.')).toBeVisible();
    await expect(sheet.getByRole('status')).toHaveCount(0);
    const row = sheet.locator('li').filter({ hasText: text });
    try {
      await expect(row).toHaveCount(present ? 1 : 0, { timeout: 1500 });
    } finally {
      await sheet.getByRole('button', { name: 'Close', exact: true }).click();
    }
  }).toPass({ timeout: 45_000 });
}

test('drafts are encrypted, synced to a second device with their photo, kept apart and gone once posted', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const owner = account('draftowner');
  const laptopContext = await browser.newContext({ viewport: { width: 1440, height: 900 }, recordVideo: { dir: info.outputPath('laptop-recording') } });
  try {
    await signUp(page, owner);
    const cli = cliDevice();
    await cli.login(owner.email);
    cli.run(['development-entitlement']);
    const laptop = await laptopContext.newPage();
    await logIn(laptop, owner);
    captions.begin();

    // The phone writes a draft with a photo. The record the server stores is ciphertext only.
    const records: string[] = [];
    page.on('request', (r) => { if (r.url().startsWith(API_URL + '/records/') && r.method() === 'PUT') records.push(r.postData() ?? ''); });
    await page.goto('/#posts');
    const composer = composerOf(page);
    const createSheet = page.getByRole('dialog', { name: 'Create post', exact: true });
    const refined = await isRefined(page);
    if (!refined) {
      // The floating + is hidden while the expanded composer is on screen, so the draft starts in the sheet.
      await page.getByRole('button', { name: 'Create post', exact: true }).click();
      await expect(createSheet.getByRole('form', { name: 'Create a post' })).toBeVisible();
    }
    await composer.getByRole('textbox', { name: 'Your post' }).fill('Picnic by the canal');
    const chooser = page.waitForEvent('filechooser');
    await openPostAttachmentChooser(composer);
    await (await chooser).setFiles({ name: 'canal.jpg', mimeType: 'image/jpeg', buffer: await drawn(page, '#2f8f5b') });
    if (refined) {
      // Refined: the box is written in where it stands. While it is open there is no plus and no sheet.
      await expect(composer).toHaveAttribute('data-expanded', 'true');
      await expect(page.getByRole('button', { name: 'Create post', exact: true })).toHaveCount(0);
      await expect(createSheet).toHaveCount(0);
    }
    await expect(composer.getByRole('textbox', { name: 'Your post' })).toHaveValue('Picnic by the canal');
    await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible({ timeout: 60_000 });
    await draftListed(page, composer, 'Picnic by the canal');
    expect(records.length).toBeGreaterThan(0);
    for (const body of records) {
      expect(body).not.toContain('Picnic');
      expect(body).not.toContain('canal');
      expect(body).toContain('"purpose":"post_draft"');
    }
    await page.screenshot({ path: info.outputPath('phone-draft.png'), scale: 'css' });
    captions.endStep('The phone keeps the draft open while its photo uploads. The draft is stored end-to-end encrypted.');
    if (refined) {
      // The × is there while the text is being written; it leaves the draft as it is.
      const close = composer.getByRole('button', { name: 'Close, keep as draft', exact: true });
      await composer.getByRole('textbox', { name: 'Your post' }).click();
      await close.click();
      await expect(close).toHaveCount(0);
    } else await createSheet.getByRole('button', { name: 'Close new item' }).click();
    await expect(createSheet).toHaveCount(0);
    await expect(composer.getByRole('textbox', { name: 'Your post' })).toHaveValue('Picnic by the canal');
    if (refined) {
      // The closed box keeps the photo behind a small sign; a tap on it opens the box with the photo again.
      await expect(composer).not.toHaveAttribute('data-expanded', 'true');
      await composer.getByRole('button', { name: 'Attachments', exact: true }).click();
      await expect(composer).toHaveAttribute('data-expanded', 'true');
    }
    await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible();

    // The laptop lists the draft and opens it with its photo, decrypted there.
    const laptopComposer = await openComposer(laptop);
    await draftListed(laptop, laptopComposer, 'Picnic by the canal');
    const sheet = await openDrafts(laptop, laptopComposer);
    const row = sheet.locator('li').filter({ hasText: 'Picnic by the canal' });
    await expect(row).toContainText('1 attachment');
    await laptop.screenshot({ path: info.outputPath('laptop-drafts.png'), scale: 'css' });
    await row.getByRole('button', { name: 'Open', exact: true }).click();
    await expect(sheet).toHaveCount(0);
    await expect(laptopComposer.getByRole('textbox', { name: 'Your post' })).toHaveValue('Picnic by the canal');
    const photo = laptopComposer.getByRole('img', { name: 'photo uploaded' });
    await expect(photo).toBeVisible({ timeout: 30_000 });
    // The check mark sits beside the preview; the decrypted picture is the tile's <img>.
    const picture = laptopComposer.getByRole('img', { name: "Photo preview", exact: true });
    await expect
      .poll(() => picture.evaluate((img: HTMLImageElement) => img.complete && img.naturalWidth > 0))
      .toBe(true);
    await laptop.screenshot({ path: info.outputPath('laptop-opened.png'), scale: 'css' });
    captions.endStep('The laptop opens the same draft. Its photo is decrypted on the laptop.');

    // A second draft from the laptop shows up on the phone; the first stays.
    const more = await openDrafts(laptop, laptopComposer);
    await more.getByRole('button', { name: 'New draft', exact: true }).click();
    await expect(laptopComposer.getByRole('textbox', { name: 'Your post' })).toHaveValue('');
    await laptopComposer.getByRole('textbox', { name: 'Your post' }).fill('Ideas for the garden names');
    await draftListed(page, composer, 'Ideas for the garden names');
    await draftListed(page, composer, 'Picnic by the canal');
    captions.endStep('A second draft started on the laptop is listed on the phone next to the first.');

    // The laptop posts the photo draft: it is gone from every device's list, the other stays.
    const back = await openDrafts(laptop, laptopComposer);
    await back.locator('li').filter({ hasText: 'Picnic by the canal' }).getByRole('button', { name: 'Open', exact: true }).click();
    await expect(laptopComposer.getByRole('textbox', { name: 'Your post' })).toHaveValue('Picnic by the canal');
    await expect(laptopComposer.getByRole('img', { name: 'photo uploaded' })).toBeVisible({ timeout: 30_000 });
    await laptopComposer.getByRole('textbox', { name: 'Your post' }).fill('Picnic by the canal at noon');
    const posted = laptop.waitForResponse((r) => r.url() === API_URL + '/posts' && r.request().method() === 'POST');
    await laptopComposer.getByRole('button', { name: 'Post', exact: true }).click();
    expect((await posted).ok()).toBe(true);
    await expect(laptop.locator('#main-content [data-pinned-post]')).toContainText('Picnic by the canal at noon');
    await draftListed(page, composer, 'Picnic by the canal', false);
    await draftListed(page, composer, 'Ideas for the garden names');
    await page.screenshot({ path: info.outputPath('phone-after-post.png'), scale: 'css' });
    captions.endStep('Posted from the laptop: the draft is gone on the phone too. The other draft stays.');
    await captions.save();
  } finally {
    await laptopContext.close();
  }
});
