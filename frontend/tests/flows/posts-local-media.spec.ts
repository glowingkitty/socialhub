import { openPostAttachmentChooser } from '../post-composer';
import { expect, test, type Page } from '@playwright/test';
import { openSettings } from '../settings';
import { openLatestOwnPost, ownPostOnProfile } from '../latest-own-post';

import { svgFile } from '../fixtures/document-attachments.mjs';

async function picture(page: Page, name: string, width: number, height: number, orientation?: number) {
  const mimeType = name.endsWith('.jpg') ? 'image/jpeg' : 'image/png';
  const bytes = await page.evaluate(({ width, height, mimeType }) => {
    const canvas = Object.assign(document.createElement('canvas'), { width, height });
    const context = canvas.getContext('2d')!;
    context.fillStyle = '#346a63';
    context.fillRect(0, 0, width, height);
    context.fillStyle = '#fed796';
    context.fillRect(0, 0, width / 2, height);
    return canvas.toDataURL(mimeType).split(',')[1];
  }, { width, height, mimeType });
  const body = Buffer.from(bytes, 'base64');
  if (!orientation) return { name, mimeType, buffer: body };
  // APP1 with a TIFF IFD holding Orientation and a GPS IFD pointer.
  const exif = Buffer.from([
    0xff, 0xe1, 0, 48, 0x45, 0x78, 0x69, 0x66, 0, 0,
    0x49, 0x49, 0x2a, 0, 8, 0, 0, 0, 2, 0,
    0x12, 0x01, 3, 0, 1, 0, 0, 0, orientation, 0, 0, 0,
    0x25, 0x88, 4, 0, 1, 0, 0, 0, 38, 0, 0, 0,
    0, 0, 0, 0, 0, 0,
  ]);
  return { name, mimeType, buffer: Buffer.concat([body.subarray(0, 2), exif, body.subarray(2)]) };
}

async function video(page: Page) {
  const generated = await page.evaluate(async () => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 120, height: 80 });
    const context = canvas.getContext('2d')!;
    const stream = canvas.captureStream(24);
    const recorder = new MediaRecorder(stream, { mimeType: 'video/webm;codecs=vp8' });
    const chunks: Blob[] = [];
    recorder.ondataavailable = ({ data }) => chunks.push(data);
    const done = new Promise<void>((resolve) => { recorder.onstop = () => resolve(); });
    recorder.start();
    for (let frame = 0; frame < 16; frame++) {
      context.fillStyle = frame % 2 ? '#eeb44d' : '#27847a';
      context.fillRect(0, 0, 120, 80);
      context.fillStyle = '#17342a';
      context.fillRect(frame * 4, 15, 24, 40);
      await new Promise((resolve) => setTimeout(resolve, 50));
    }
    recorder.stop();
    await done;
    stream.getTracks().forEach((track) => track.stop());
    return Array.from(new Uint8Array(await new Blob(chunks, { type: 'video/webm' }).arrayBuffer()));
  });
  return { name: 'generated-short.webm', mimeType: 'video/webm', buffer: Buffer.from(generated) };
}

async function deliverImage(page: Page, eventType: 'drop' | 'paste', target: string) {
  const payload = await picture(page, 'synthetic.png', 48, 24);
  await page.locator(target).evaluate((element, { eventType, data }) => {
    const transfer = new DataTransfer();
    transfer.items.add(new File([new Uint8Array(data)], 'synthetic.png', { type: 'image/png' }));
    const event = eventType === 'drop'
      ? new DragEvent('drop', { bubbles: true, cancelable: true, dataTransfer: transfer })
      : new ClipboardEvent('paste', { bubbles: true, cancelable: true, clipboardData: transfer });
    element.dispatchEvent(event);
  }, { eventType, data: [...payload.buffer] });
}

const composerOn = (page: Page) => page.locator('#main-content [data-post-composer]');
const pinOn = (page: Page) => page.locator('#main-content [data-pinned-post]');
const postButton = (page: Page) => composerOn(page).getByRole('button', { name: 'Post', exact: true });
const inputOn = (page: Page) => composerOn(page).locator('input[data-post-attachment]');

test('generated JPEG and PNG are prepared, posted locally, shown in grid and kept until reset', async ({ page }) => {
  const outgoing: string[] = [];
  page.on('request', (request) => {
    if (/^https?:/.test(request.url()) && (request.method() !== 'GET' || request.postDataBuffer())) outgoing.push(request.url());
  });
  await page.goto('/#posts');
  const composer = composerOn(page);
  const caption = 'Local media with two images';
  await expect(postButton(page)).toHaveCount(0);
  const chooser = page.waitForEvent('filechooser');
  await openPostAttachmentChooser(composer);
  await (await chooser).setFiles([
    await picture(page, 'rotated-large.jpg', 2250, 900, 6),
    await picture(page, 'second.png', 80, 120),
  ]);
  await expect(composer.getByAltText('Photo preview')).toHaveCount(2);
  await expect(postButton(page)).toBeEnabled();
  await composer.getByRole('textbox').fill(caption);
  await postButton(page).click();
  const pin = pinOn(page);
  await expect(pin).toContainText(caption);
  await expect(pin.locator('[data-latest-thumb] img')).toHaveAttribute('src', /^blob:/);
  const id = (await pin.getAttribute('data-post-id'))!;
  // The row opens media in the viewer, which has no media count; the post's full card (count,
  // feed-size picture) opens from the grid's own row: viewer, then View post.
  await page.locator('.app-shell > .grid-fab').click();
  await page.locator(`#main-content [data-latest-own="grid"] .post-grid-tile[data-post-id="${id}"]`).click();
  await page.getByRole('dialog', { name: 'Fullscreen post media' }).getByRole('button', { name: 'View post' }).click();
  const card = page.getByRole('region', { name: 'Post details' });
  // Several photos show as a grid of tiles in feed size (9d41556c; no "2 photos" badge).
  await expect(card.locator('.post-attachments-grid .post-attachment-tile')).toHaveCount(2);
  const feedImage = card.locator('.post-attachment-tile img').first();
  const asset = await feedImage.evaluate(async (img: HTMLImageElement) => {
    await img.decode();
    const bytes = new Uint8Array(await (await fetch(img.src)).arrayBuffer());
    const exif = bytes.some((byte, index) => byte === 0xff && bytes[index + 1] === 0xe1);
    return { width: img.naturalWidth, height: img.naturalHeight, exif };
  });
  // Cards show the feed size, long edge PHOTO_FEED_EDGE = 1280 (thumb, feed and full sizes since
  // 29acd7ac): the 2250×900 photo, rotated upright by its EXIF orientation, becomes 512×1280.
  expect(asset).toEqual({ width: 512, height: 1280, exif: false });

  await page.reload();
  await expect((await ownPostOnProfile(page, id)).locator('.post-attachment-tile img').first()).toHaveAttribute('src', /^blob:/);
  await page.goto('/?panel=profile:me#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await profile.getByRole('group', { name: 'Profile post views' }).getByRole('button', { name: /grid/i }).click();
  const tile = profile.locator(`.post-grid-tile[data-post-id="${id}"]`);
  await expect(tile.getByText('2 photos')).toBeVisible();
  await expect(tile.locator('img')).toHaveAttribute('src', /^blob:/);
  await tile.click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  await expect(viewer).toContainText(caption);
  // The stage also holds the neighbouring post's picture for swiping (d3a67f2c): use the current one.
  const shown = viewer.locator('.stage img:not(.viewer-neighbor)');
  const first = await shown.getAttribute('src');
  await viewer.getByRole('button', { name: 'Next media' }).click();
  await expect(shown).not.toHaveAttribute('src', first!);
  await viewer.getByRole('button', { name: 'Close fullscreen media' }).click();
  await expect(viewer).toHaveCount(0);

  await page.goto('/#posts');
  await expect(pin).toHaveAttribute('data-post-id', id);
  await expect(pin.locator('[data-latest-thumb] img')).toHaveAttribute('src', /^blob:/);
  await page.keyboard.press('Control+f');
  await page.getByRole('textbox', { name: 'Search posts' }).fill('two images');
  await expect(pin).toContainText('two images');
  // The opened post (the viewer) highlights the match in its caption.
  const found = await openLatestOwnPost(page);
  await expect(found.locator('.viewer-caption-preview mark')).toHaveText('two images');
  await found.getByRole('button', { name: 'Close fullscreen media' }).click();
  await expect(found).toHaveCount(0);
  await page.getByRole('textbox', { name: 'Search posts' }).press('Escape');
  await openSettings(page, 'About');
  // Reset says where the demo data lives, on the row itself.
  await expect(page.getByTestId('reset-demo')).toContainText('Only on this device');
  await page.getByRole('button', { name: 'Reset demo data' }).click();
  await expect(pin).toHaveAttribute('data-post-id', 'my-workbench-update');
  await page.reload();
  await expect(pin).toHaveAttribute('data-post-id', 'my-workbench-update');
  expect(outgoing).toEqual([]);
});

test('generated video has a duration and poster and plays from the profile grid', async ({ page }) => {
  await page.goto('/#posts');
  const clip = await video(page);
  await inputOn(page).setInputFiles(clip);
  await expect(composerOn(page).getByAltText('Video preview')).toBeVisible();
  await composerOn(page).getByRole('textbox').fill('Local video caption');
  await postButton(page).click();
  await expect(pinOn(page)).toContainText('Local video caption');
  await expect(pinOn(page).locator('[data-latest-thumb] .latest-own-play')).toBeVisible();
  const id = await pinOn(page).getAttribute('data-post-id');
  await page.goto('/?panel=profile:me#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await profile.getByRole('group', { name: 'Profile post views' }).getByRole('button', { name: /grid/i }).click();
  const tile = profile.locator(`.post-grid-tile[data-post-id="${id}"]`);
  await expect(tile.getByText(/^0:\d\d$/)).toBeVisible();
  await tile.click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  await expect(viewer).toContainText('Local video caption');
  await expect(viewer.locator('video')).toHaveAttribute('poster', /^blob:/);
  await expect(viewer.locator('video')).toHaveAttribute('src', /^blob:/);
  await viewer.getByRole('button', { name: 'Play video', exact: true }).click();
  await expect.poll(() => viewer.locator('video').evaluate((element: HTMLVideoElement) => element.currentTime)).toBeGreaterThan(0);
  await expect(viewer.locator('.stage')).toHaveCSS('outline-style', 'none');
});

test('unsupported and oversized files, drag and drop, paste, removal and quota recovery', async ({ page }) => {
  await page.addInitScript(() => {
    // Own demo posts are sealed in `socialhub-ui-demo-posts-v2` (lib/secure-store.ts).
    const put = IDBObjectStore.prototype.put;
    IDBObjectStore.prototype.put = function (value, key) {
      if (this.name === 'items' && this.transaction.db.name.startsWith('socialhub-ui-demo-posts-v2') && sessionStorage.getItem('simulatePostQuota')) {
        throw new DOMException('Synthetic storage cap', 'QuotaExceededError');
      }
      return put.call(this, value, key);
    };
  });
  await page.goto('/#posts');
  const composer = composerOn(page);
  // Plain text is a post document since a5bc8d71; an unknown binary is still refused.
  await inputOn(page).setInputFiles({ name: 'wrong.bin', mimeType: 'application/octet-stream', buffer: Buffer.from('invalid') });
  await expect(composer.getByRole('alert')).toContainText('Choose a JPEG');
  await composer.evaluate((element) => {
    const transfer = new DataTransfer();
    transfer.items.add(new File([new ArrayBuffer(40 * 1024 * 1024 + 1)], 'large.jpg', { type: 'image/jpeg' }));
    element.dispatchEvent(new DragEvent('drop', { bubbles: true, dataTransfer: transfer }));
  });
  await expect(composer.getByRole('alert')).toContainText('up to 40 MB');
  await deliverImage(page, 'drop', '[data-post-composer]');
  await expect(composer.getByAltText('Photo preview')).toBeVisible();
  await composer.getByRole('button', { name: 'Remove photo' }).click();
  await expect(postButton(page)).toHaveCount(0);
  await deliverImage(page, 'paste', '[data-post-composer] textarea');
  await expect(postButton(page)).toBeEnabled();
  await page.evaluate(() => sessionStorage.setItem('simulatePostQuota', '1'));
  await postButton(page).click();
  await expect(composer.getByRole('alert')).toContainText('out of demo storage');
  await expect(composer.getByAltText('Photo preview')).toBeVisible();
  await expect(pinOn(page)).toHaveAttribute('data-post-id', 'my-workbench-update');
  await page.evaluate(() => sessionStorage.removeItem('simulatePostQuota'));
  await postButton(page).click();
  await expect(pinOn(page)).not.toHaveAttribute('data-post-id', 'my-workbench-update');
  await expect(pinOn(page).locator('[data-latest-thumb] img')).toBeVisible();
  await pinOn(page).click();
  await expect(page.getByRole('dialog', { name: 'Fullscreen post media' })).toBeVisible();
});


test('SVG post attachment is stripped and rasterized before preview and publish', async ({ page }) => {
  const unexpected: string[] = [];
  await page.route('https://invalid.example/**', (route) => {
    unexpected.push(route.request().url());
    return route.abort();
  });
  await page.goto('/#posts');
  const composer = composerOn(page);
  await inputOn(page).setInputFiles(svgFile);
  const draft = composer.getByAltText('Photo preview');
  await expect(draft).toBeVisible();
  expect(await draft.evaluate(async (img: HTMLImageElement) => (await fetch(img.src)).headers.get('content-type'))).toMatch(/^image\/(?:png|webp)$/);
  await composer.getByRole('textbox').fill('A rasterized SVG sign');
  await postButton(page).click();
  await expect(pinOn(page)).toContainText('A rasterized SVG sign');
  const preview = pinOn(page).locator('[data-latest-thumb] img');
  await expect(preview).toBeVisible();
  expect(await preview.evaluate(async (img: HTMLImageElement) => (await fetch(img.src)).headers.get('content-type'))).toMatch(/^image\/(?:png|webp)$/);
  expect(unexpected).toHaveLength(0);
});
