import { existsSync, readFileSync } from 'node:fs';
import { expect, test, type Page } from '@playwright/test';
import { account, skipPublicPhoto, startSignUp } from './backend';
import { API_URL } from '../../playwright.real.config';

// The private profile picture with the REAL on-device models (owner decisions of 6, 11 and 12 Dec
// 2026; docs/specs/profile-images.md "Private picture and background: checked on the device").
// No stand-in worker: the browser downloads the pinned Desert Ant Face and Moderator models from
// the web build, refuses a picture without a face and saves a portrait. The server only ever gets
// three digests and the encrypted sizes. The portrait is the inventoried demo photo
// static/images/lena.jpg (docs/reports/media-inventory.md), which other tests already upload.

const NO_FACE_TEXT = 'We couldn’t clearly see a face. Your private photo should show you, so people you’ve met can recognise you.';
// Read lazily: with the non-original media removed the file is absent, and a missing file at
// import time stopped the whole real-backend suite from collecting any test.
const portraitUrl = new URL('../../static/images/lena.jpg', import.meta.url);
const portrait = () => readFileSync(portraitUrl);

async function plain(page: Page) {
  const data = await page.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = 800;
    canvas.height = 1000;
    const g = canvas.getContext('2d')!;
    g.fillStyle = 'rgb(90,150,210)';
    g.fillRect(0, 0, 800, 1000);
    g.fillStyle = 'rgb(79,138,60)';
    g.fillRect(0, 650, 800, 350);
    return canvas.toDataURL('image/jpeg', 0.92).split(',')[1];
  });
  return { name: 'plain.jpg', mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}

test('a private picture is checked by the real models on the device; only digests and ciphertext leave it', async ({ page }, info) => {
  test.skip(!existsSync(portraitUrl), 'the inventoried demo portrait is not in this checkout');
  test.setTimeout(300_000);
  const outside: string[] = [];
  const checks: { url: string; body: unknown }[] = [];
  const carriesPortrait: string[] = [];
  const marker = portrait().subarray(400, 1424);
  page.on('request', (request) => {
    const url = new URL(request.url());
    if (request.method() === 'POST' && /\/images\/(?:private-)?check$/.test(url.pathname)) {
      checks.push({ url: `${url.origin}${url.pathname}`, body: request.postDataJSON() });
    }
    const body = request.postDataBuffer();
    if (body?.includes(marker) || body?.includes(Buffer.from(marker.toString('base64').slice(0, 900)))) {
      carriesPortrait.push(url.href);
    }
    const local = ['localhost', '127.0.0.1'].includes(url.hostname) || ['data:', 'blob:'].includes(url.protocol);
    if (!local) outside.push(`${request.method()} ${url.origin}${url.pathname}`);
  });

  const a = account('realmodels');
  await startSignUp(page, a);
  await skipPublicPhoto(page);
  const first = page.getByRole('dialog', { name: 'Add a photo of your face' });
  await expect(first).toBeVisible();
  await first.getByRole('textbox', { name: 'Private name' }).fill(a.username);

  // No face: the real face model refuses it on the device; nothing is registered.
  await first.getByLabel('Add a photo of your face', { exact: true }).setInputFiles(await plain(page));
  await expect(first.getByRole('img', { name: 'Your private photo' })).toBeVisible();
  await first.getByRole('button', { name: 'Use this photo' }).click();
  await expect(first.getByRole('alert')).toHaveText(NO_FACE_TEXT, { timeout: 180_000 });
  expect(checks).toEqual([]);
  await page.screenshot({ path: info.outputPath('real-models-no-face.png') });

  // A portrait: passes face and nudity on the device, then digests and encrypted sizes only.
  await first.getByLabel('Add a photo of your face', { exact: true }).setInputFiles({ name: 'portrait.jpg', mimeType: 'image/jpeg', buffer: portrait() });
  await expect(first.getByRole('img', { name: 'Your private photo' })).toBeVisible();
  await first.getByRole('button', { name: 'Use this photo' }).click();
  await expect(first.getByRole('button', { name: 'Change photo', exact: true })).toBeVisible({ timeout: 180_000 });
  await expect(first.getByRole('alert')).toHaveCount(0);
  await page.screenshot({ path: info.outputPath('real-models-saved.png') });

  expect(checks).toEqual([{
    url: API_URL + '/images/private-check',
    body: { evidence: null, sha256s: Array.from({ length: 3 }, () => expect.stringMatching(/^[a-f0-9]{64}$/)) },
  }]);
  expect(carriesPortrait).toEqual([]);
  // Off this machine only the licence telemetry may go (the models come from the web build).
  for (const request of outside) {
    expect(request).toMatch(/^POST https:\/\/events\.desertant\.com\/api\/v1\/(?:license|activate)$/);
  }
});
