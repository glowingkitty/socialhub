import { expect, test, type Page } from '@playwright/test';
import { readFile } from 'node:fs/promises';

// Marco, 29 Nov 2026 (docs/specs/chat-media.md): photos and videos in chats get thumbnails made
// on the device, render at their final size at once (blurred preview, no layout jump), a play
// icon and duration on videos, a grid for several, and open in the full-screen viewer with a
// download. This is the demo (kept in this browser); tests/real/chat-media.spec.ts covers accounts.

/** A synthetic photo; `exif` adds an APP1 with an orientation and a GPS pointer. */
async function picture(page: Page, name: string, width: number, height: number, exif = false) {
  const mimeType = name.endsWith('.jpg') ? 'image/jpeg' : 'image/png';
  const bytes = await page.evaluate(({ width, height, mimeType }) => {
    const canvas = Object.assign(document.createElement('canvas'), { width, height });
    const context = canvas.getContext('2d')!;
    context.fillStyle = '#346a63';
    context.fillRect(0, 0, width, height);
    context.fillStyle = '#fed796';
    context.fillRect(0, 0, width / 2, height / 2);
    return canvas.toDataURL(mimeType).split(',')[1];
  }, { width, height, mimeType });
  const body = Buffer.from(bytes, 'base64');
  if (!exif) return { name, mimeType, buffer: body };
  const app1 = Buffer.from([
    0xff, 0xe1, 0, 48, 0x45, 0x78, 0x69, 0x66, 0, 0,
    0x49, 0x49, 0x2a, 0, 8, 0, 0, 0, 2, 0,
    0x12, 0x01, 3, 0, 1, 0, 0, 0, 1, 0, 0, 0,
    0x25, 0x88, 4, 0, 1, 0, 0, 0, 38, 0, 0, 0,
    0, 0, 0, 0, 0, 0,
  ]);
  return { name, mimeType, buffer: Buffer.concat([body.subarray(0, 2), app1, body.subarray(2)]) };
}
const fixtureVideo = async () => ({
  name: 'clip.mp4', mimeType: 'video/mp4',
  buffer: await readFile(new URL('../fixtures/video/h264.mp4', import.meta.url)),
});

async function openChat(page: Page, name: string) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) }).first().click();
  await page.getByRole('log', { name: 'Messages' }).waitFor();
}
async function attachAndSend(page: Page, files: Awaited<ReturnType<typeof picture>>[], caption = '') {
  await page.getByLabel('Choose an attachment').setInputFiles(files);
  const composer = page.getByRole('dialog', { name: /^Send to / });
  if (caption) await composer.getByRole('textbox', { name: 'Caption' }).fill(caption);
  await composer.getByRole('button', { name: 'Send', exact: true }).click();
}

test('photos and a video in one message: device sizes, fixed shapes, grid, viewer and download', async ({ page }) => {
  test.setTimeout(90_000);
  await openChat(page, 'Christopher');
  const files = [await picture(page, 'landscape.jpg', 1600, 1200, true), await picture(page, 'portrait.png', 600, 1000), await fixtureVideo()];
  await page.getByLabel('Choose an attachment').setInputFiles(files);
  const composer = page.getByRole('dialog', { name: 'Send to Christopher' });
  await expect(composer.getByText('Kept in the chat', { exact: true })).toBeVisible();
  await expect(composer.getByRole('button', { name: /Preview attachment/ })).toHaveCount(3);
  await composer.getByRole('button', { name: 'Preview attachment 3' }).click();
  await expect(composer.getByLabel('Video preview')).toBeVisible();
  await composer.getByRole('button', { name: 'Preview attachment 1' }).click();
  await composer.getByRole('textbox', { name: 'Caption' }).fill('From the canal');
  await composer.getByRole('button', { name: 'Send', exact: true }).click();

  const log = page.getByRole('log', { name: 'Messages' });
  const grid = log.locator('.cm-grid[data-count="3"]').last();
  await expect(grid).toBeVisible({ timeout: 30_000 });
  await expect(grid.locator('.cm-tile')).toHaveCount(3);
  // The bubble has its final size before the thumbs are shown, and keeps it afterwards.
  const size = async () => { const b = (await grid.boundingBox())!; return { width: b.width, height: b.height }; };
  const before = await size();
  await expect(grid.locator('.cm-tile[data-state="ready"]')).toHaveCount(3);
  expect(await size()).toEqual(before);
  await expect(grid.getByRole('button', { name: /^Open video \(0:0[12]\) 3 of 3/ })).toBeVisible();
  await expect(grid.locator('.cm-duration')).toHaveText(/0:0[12]/);
  await expect(log.getByText('From the canal')).toBeVisible();

  // The viewer: open the first, move to the video, close with Escape.
  await grid.getByRole('button', { name: /^Open photo 1 of 3/ }).click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen chat media' });
  await expect(viewer).toBeVisible();
  await expect(viewer.getByText(/1 of 3/)).toBeVisible();
  await viewer.getByRole('button', { name: 'Next media' }).click();
  await expect(viewer.getByText(/2 of 3/)).toBeVisible();
  await viewer.getByRole('button', { name: 'Next media' }).click();
  await expect(viewer.getByText(/3 of 3/)).toBeVisible();
  const video = viewer.locator('video');
  await expect(video).toBeVisible();
  await expect(video).toHaveAttribute('data-ready', 'true');
  await expect(video).toHaveJSProperty('muted', true);
  await expect(video).toHaveJSProperty('loop', true);
  await expect.poll(() => video.evaluate((element) => (element as HTMLVideoElement).currentTime)).toBeGreaterThan(0);
  await viewer.getByRole('button', { name: 'Unmute video' }).click();
  await expect(video).toHaveJSProperty('muted', false);
  await viewer.getByRole('button', { name: 'Previous media' }).click();
  await viewer.getByRole('button', { name: 'Next media' }).click();
  await expect(video).toHaveJSProperty('muted', true);

  // Close and Save use the app's control colours (never plain white), like the post viewer.
  const colours = (locator: ReturnType<typeof viewer.locator>) => locator.evaluate((element) => {
    const style = getComputedStyle(element);
    return { background: style.backgroundColor, color: style.color };
  });
  const white = 'rgb(255, 255, 255)';
  for (const control of [viewer.locator('.viewer-close'), viewer.locator('.cmv-actions .button').first()]) {
    const { background, color } = await colours(control);
    expect(background).not.toBe(white);
    expect(background).not.toMatch(/^rgba\(255, 255, 255, 0\.9/);
    expect(color).not.toBe('rgb(22, 22, 22)');
  }
  expect(await colours(viewer.locator('.viewer-close'))).toEqual(await colours(viewer.locator('.viewer-playback .sound')));

  // A video zooms like a photo: double-click zooms in, double-click again is back at fit.
  const stage = viewer.locator('.stage');
  await video.dblclick();
  await expect.poll(() => stage.evaluate((element) => Number((element as HTMLElement).dataset.zoom ?? 1))).toBeGreaterThan(1);
  await video.dblclick();
  await expect.poll(() => stage.evaluate((element) => Number((element as HTMLElement).dataset.zoom ?? 1))).toBe(1);
  await page.keyboard.press('Escape');
  await expect(viewer).toHaveCount(0);

  // Download: the prepared full size, named after the original, with no EXIF or location.
  await grid.getByRole('button', { name: /^Open photo 1 of 3/ }).click();
  const download = page.waitForEvent('download');
  await viewer.getByRole('button', { name: 'Download' }).click();
  const saved = await download;
  expect(saved.suggestedFilename()).toBe('landscape.jpg');
  const bytes = await readFile((await saved.path())!);
  expect(bytes.subarray(0, 2)).toEqual(Buffer.from([0xff, 0xd8]));
  expect(bytes.includes(Buffer.from('Exif'))).toBe(false);
  await page.keyboard.press('Escape');

  // The chat list says what was sent; the demo keeps it across a reload.
  await page.reload();
  await openChat(page, 'Christopher');
  await expect(page.getByRole('log', { name: 'Messages' }).locator('.cm-grid[data-count="3"] .cm-tile[data-state="ready"]')).toHaveCount(3);
});

test('one photo keeps its aspect ratio; more than four show +N; groups work too', async ({ page }) => {
  await openChat(page, 'Friday Makers');
  await attachAndSend(page, [await picture(page, 'tall.png', 600, 1000)]);
  const log = page.getByRole('log', { name: 'Messages' });
  const single = log.locator('.cm-grid.single').last();
  await expect(single.locator('.cm-tile[data-state="ready"]')).toHaveCount(1);
  const box = (await single.boundingBox())!;
  expect(box.height / box.width).toBeCloseTo(1000 / 600, 1);

  const six = [];
  for (let i = 0; i < 6; i++) six.push(await picture(page, `p${i}.png`, 400 + i * 10, 300));
  await attachAndSend(page, six);
  const grid = log.locator('.cm-grid[data-count="4"]').last();
  await expect(grid.locator('.cm-tile')).toHaveCount(4);
  await expect(grid.locator('.cm-more')).toHaveText('+2');
  await expect(grid.locator('.cm-tile[data-state="ready"]')).toHaveCount(4);
  // Thumbnails show at once now (prepared in the composer); wait until it is stored.
  await expect(grid.locator('.cm-upload')).toHaveCount(0, { timeout: 30_000 });
  await page.goto('/#chats');
  await expect(page.getByRole('button', { name: /^Open conversation with Friday Makers, group/ })).toContainText('6 photos');
});
