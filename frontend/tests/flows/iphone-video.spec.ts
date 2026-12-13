/**
 * Videos as an iPhone hands them to Safari: HEVC (hvc1) in a QuickTime MOV with a portrait
 * rotation, and H.264 in MP4. Runs in every project; the `iphone-webkit` project (WebKit with
 * iPhone 15 emulation) is the iOS Safari target. Fixtures: scripts/make-video-fixtures.sh.
 */
import { ownPostOnProfile } from '../latest-own-post';
import { expect, test, type Page } from '@playwright/test';
import { readFileSync } from 'node:fs';

const clip = (name: string) => ({
  name,
  mimeType: name.endsWith('.mov') ? 'video/quicktime' : 'video/mp4',
  buffer: readFileSync(new URL(`../fixtures/video/${name}`, import.meta.url)),
});

const composerOn = (page: Page) => page.locator('#main-content [data-post-composer]');
const inputOn = (page: Page) => composerOn(page).locator('input[data-post-attachment]');
const postButton = (page: Page) => composerOn(page).getByRole('button', { name: 'Post', exact: true });
const pinOn = (page: Page) => page.locator('#main-content [data-pinned-post]');

/** What the media pipeline prepares for this clip, run in the page (dev server only). */
async function prepared(page: Page, name: string) {
  const { buffer, mimeType } = clip(name);
  return page.evaluate(async ({ data, name, mimeType }) => {
    const module = '/src/lib/demo-post-media.ts';
    const media = await import(/* @vite-ignore */ module) as typeof import('../../src/lib/demo-post-media');
    const file = new File([new Uint8Array(data)], name, { type: mimeType });
    try {
      const item = await media.preparePostMedia(file);
      const thumb = await createImageBitmap(item.thumbnail);
      return {
        ok: true, width: item.width, height: item.height, duration: item.duration, type: item.file.type,
        size: item.file.size, keyframes: item.keyframes?.length ?? 0, thumb: [thumb.width, thumb.height],
      };
    } catch (error) {
      return { ok: false, error: (error as Error).message };
    }
  }, { data: [...buffer], name, mimeType });
}

async function attachAndPost(page: Page, name: string, caption: string) {
  await page.goto('/#posts');
  await inputOn(page).setInputFiles(clip(name));
  const composer = composerOn(page);
  await expect(composer.getByAltText('Video preview')).toBeVisible({ timeout: 20000 });
  await expect(composer.getByRole('alert')).toHaveCount(0);
  await expect(composer).not.toContainText('couldn’t be played');
  await expect(composer.getByText(/^0:0\d$/)).toBeVisible();
  // Playwright's WebKit runs ephemeral sessions, where IndexedDB can't store Blobs, so the demo
  // can't save a local post there (Safari on an iPhone can, and live posts upload instead).
  if (test.info().project.name === 'iphone-webkit') return;
  await composer.getByRole('textbox').fill(caption);
  await postButton(page).click();
  await expect(pinOn(page)).toContainText(caption);
  await expect(pinOn(page).locator('[data-latest-thumb] .latest-own-play')).toBeVisible();
  // The row has no duration; the post's full card (own profile) shows it.
  const card = await ownPostOnProfile(page, (await pinOn(page).getAttribute('data-post-id'))!);
  await expect(card).toContainText(caption);
  await expect(card.getByText(/^0:0\d$/)).toBeVisible();
}

test.describe('iPhone videos', () => {
  test.skip(!!process.env.PW_BASE_URL, 'imports the pipeline from the dev server');

  test('H.264 MP4 keeps its picture: poster and keyframes from real frames', async ({ page }) => {
    await page.goto('/#posts');
    const result = await prepared(page, 'h264.mp4');
    expect(result).toMatchObject({ ok: true, width: 1280, height: 720, keyframes: 4, type: 'video/mp4' });
    expect(result.duration).toBeCloseTo(1.5, 1);
    expect(result.thumb).toEqual([480, 270]);
    await attachAndPost(page, 'h264.mp4', 'H.264 from an iPhone');
  });

  test('HEVC MOV with rotation is accepted, upright, and never reported as unplayable', async ({ page, browserName }) => {
    await page.goto('/#posts');
    const result = await prepared(page, 'iphone-hevc.mov');
    // Portrait: the 90° display rotation is applied.
    expect(result).toMatchObject({ ok: true, width: 1080, height: 1920 });
    expect(result.duration).toBeCloseTo(1.5, 1);
    expect(result.thumb).toEqual([270, 480]);
    // Without an H.264 encoder here its own streams are remuxed into a new MP4 (no metadata);
    // the original file is never uploaded.
    expect(result.type).toBe('video/mp4');
    // WebKit decodes HEVC with WebCodecs, so the poster and keyframes are real frames; where
    // neither WebCodecs nor <video> can decode HEVC (Chromium on Linux), a plain poster is used.
    if (browserName === 'webkit') expect(result.keyframes).toBe(4);
    await attachAndPost(page, 'iphone-hevc.mov', 'HEVC from an iPhone');
  });

  test('without WebCodecs and without <video> decoding, its streams are remuxed into an MP4 with a plain poster', async ({ page }) => {
    await page.addInitScript(() => {
      for (const name of ['VideoDecoder', 'VideoEncoder', 'AudioDecoder', 'AudioEncoder'])
        Reflect.deleteProperty(globalThis, name);
      // As if this <video> could load nothing (iOS Safari in Low Power Mode, or an unknown codec).
      HTMLMediaElement.prototype.load = function () { queueMicrotask(() => this.dispatchEvent(new Event('error'))); };
    });
    await page.goto('/#posts');
    const result = await prepared(page, 'iphone-hevc.mov');
    expect(result).toMatchObject({ ok: true, width: 1080, height: 1920, keyframes: 0, type: 'video/mp4' });
    expect(result.thumb).toEqual([270, 480]);
    await attachAndPost(page, 'iphone-hevc.mov', 'Remuxed MOV');
  });
});
