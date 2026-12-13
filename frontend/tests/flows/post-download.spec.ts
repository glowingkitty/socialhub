/**
 * "Download" on one's own posts (docs/specs/posting.md "Media metadata"): the photos and videos
 * at the quality stored for the post, never on someone else's post. Generated pictures only.
 */
import { expect, test, type Locator, type Page } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { readZip } from '../../src/lib/privacy/zip';
import { ownPostOnProfile } from '../latest-own-post';

async function picture(page: Page, name: string, colour: string) {
  const bytes = await page.evaluate((fill) => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 320, height: 240 });
    const context = canvas.getContext('2d')!;
    context.fillStyle = fill;
    context.fillRect(0, 0, 320, 240);
    return canvas.toDataURL('image/jpeg', 0.9).split(',')[1];
  }, colour);
  return { name, mimeType: 'image/jpeg', buffer: Buffer.from(bytes, 'base64') };
}

const composerOn = (page: Page) => page.locator('#main-content [data-post-composer]');
const pinOn = (page: Page) => page.locator('#main-content [data-pinned-post]');

async function postPhotos(page: Page, caption: string, files: Awaited<ReturnType<typeof picture>>[]) {
  const composer = composerOn(page);
  await composer.locator('input[data-post-attachment]').setInputFiles(files);
  await expect(composer.getByAltText('Photo preview')).toHaveCount(files.length);
  await composer.getByRole('textbox').fill(caption);
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(pinOn(page)).toContainText(caption);
  // The row opens a media post in the viewer, which has no Post options: the full card is on the
  // own profile's Posts tab.
  return ownPostOnProfile(page, (await pinOn(page).getAttribute('data-post-id'))!);
}

async function download(page: Page, card: Locator, label: string) {
  await card.getByRole('button', { name: 'Post options' }).click();
  const saving = page.waitForEvent('download');
  await page.getByRole('menuitem', { name: label, exact: true }).click();
  const file = await saving;
  return { name: file.suggestedFilename(), bytes: readFileSync((await file.path())!) };
}

test('own posts offer Download with the stored files; others’ posts do not', async ({ page }) => {
  await page.goto('/#posts');
  const first = await postPhotos(page, 'One photo to keep', [await picture(page, 'one.jpg', '#346a63')]);
  const shown = await first.locator('.post-media').evaluate(async (img: HTMLImageElement) => img.src);
  expect(shown).toMatch(/^blob:/);
  const one = await download(page, first, 'Download photo');
  expect(one.name).toMatch(/^SocialHub photo \d{4}-\d\d-\d\d \d\d-\d\d\.jpg$/);
  expect([...one.bytes.subarray(0, 3)]).toEqual([0xff, 0xd8, 0xff]);
  // The stored full size: 320 × 240 is under 2560 px, so it keeps its size.
  const size = await page.evaluate(async (data) => {
    const bitmap = await createImageBitmap(new Blob([new Uint8Array(data)]));
    return [bitmap.width, bitmap.height];
  }, [...one.bytes]);
  expect(size).toEqual([320, 240]);

  await page.goto('/#posts');
  const second = await postPhotos(page, 'Two photos to keep', [await picture(page, 'a.jpg', '#c45a3c'), await picture(page, 'b.jpg', '#2f6f8f')]);
  const both = await download(page, second, 'Download photos');
  expect(both.name).toMatch(/^SocialHub post .*\.zip$/);
  const zip = await readZip(new Blob([both.bytes]));
  expect([...zip.keys()].map((name) => name.replace(/\d{4}-\d\d-\d\d \d\d-\d\d/, 'DATE'))).toEqual(['SocialHub photo DATE 1.jpg', 'SocialHub photo DATE 2.jpg']);

  // Someone else's post: report, never download.
  await page.goto('/#posts');
  const other = page.locator('#main-content article').filter({ hasNotText: /to keep/ })
    .filter({ has: page.getByRole('button', { name: 'Post options' }) }).first();
  await other.getByRole('button', { name: 'Post options' }).click();
  const menu = page.getByRole('menu', { name: 'Post options' });
  await expect(menu.getByRole('menuitem', { name: 'Report post' })).toBeVisible();
  await expect(menu.getByRole('menuitem', { name: /Download/ })).toHaveCount(0);
});
