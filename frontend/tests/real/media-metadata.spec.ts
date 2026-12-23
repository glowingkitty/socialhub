import { openPostAttachmentChooser } from '../post-composer';
/**
 * Media metadata against the real server and the WASM core (docs/specs/posting.md "Media
 * metadata"): photos and videos are stored without location, camera, dates or comments; a public
 * item the AI check flags carries the IPTC Digital Source Type marker and nothing else; the
 * author's "Download" and the data export give exactly the stored bytes. Synthetic media only:
 * the photos are drawn here and the EXIF/XMP blocks are written by this test.
 */
import { expect, test, type Locator, type Page } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { readZip } from '../../src/lib/privacy/zip';
import { API_URL } from '../../playwright.real.config';
import { openSettings } from '../settings';
import { account, cliDevice, signUp } from './backend';
import { ownPostOnProfile } from '../latest-own-post';

const AI = 'http://cv.iptc.org/newscodes/digitalsourcetype/trainedAlgorithmicMedia';
const has = (bytes: Buffer, text: string | number[]) => bytes.includes(typeof text === 'string' ? Buffer.from(text, 'latin1') : Buffer.from(text));

/** A photo drawn on a canvas, as JPEG bytes. */
async function drawn(page: Page, colour: string) {
  const data = await page.evaluate((fill) => {
    const canvas = document.createElement('canvas');
    canvas.width = 640;
    canvas.height = 480;
    const g = canvas.getContext('2d')!;
    g.fillStyle = fill;
    g.fillRect(0, 0, 640, 480);
    g.fillStyle = '#ffffff';
    g.fillRect(40, 40, 80, 60);
    return canvas.toDataURL('image/jpeg', 0.9).split(',')[1];
  }, colour);
  return Buffer.from(data, 'base64');
}

const segment = (marker: number, data: Buffer) => Buffer.concat([Buffer.from([0xff, marker, (data.length + 2) >> 8, (data.length + 2) & 0xff]), data]);

/** EXIF as a phone writes it (camera make, GPS latitude, date), an XMP place and a comment. */
function withPhoneMetadata(jpeg: Buffer) {
  const tiff = Buffer.alloc(96);
  tiff.write('II*\0', 0, 'latin1');
  tiff.writeUInt32LE(8, 4);
  tiff.writeUInt16LE(2, 8);
  // Make (ASCII, 8 bytes at 38), GPS IFD pointer (at 46).
  tiff.writeUInt16LE(0x010f, 10); tiff.writeUInt16LE(2, 12); tiff.writeUInt32LE(8, 14); tiff.writeUInt32LE(38, 18);
  tiff.writeUInt16LE(0x8825, 22); tiff.writeUInt16LE(4, 24); tiff.writeUInt32LE(1, 26); tiff.writeUInt32LE(46, 30);
  tiff.writeUInt32LE(0, 34);
  tiff.write('TestCam\0', 38, 'latin1');
  tiff.writeUInt16LE(1, 46);
  tiff.writeUInt16LE(1, 48); tiff.writeUInt16LE(2, 50); tiff.writeUInt32LE(2, 52); tiff.write('N\0', 56, 'latin1');
  tiff.writeUInt32LE(0, 60);
  // A capture date after the IFDs (DateTimeOriginal as a camera writes it).
  tiff.write('2026:05:04 10:00:00\0', 64, 'latin1');
  const exif = Buffer.concat([Buffer.from('Exif\0\0', 'latin1'), tiff]);
  const xmp = Buffer.from('http://ns.adobe.com/xap/1.0/\0<x:xmpmeta><photoshop:City>Berlin</photoshop:City></x:xmpmeta>', 'latin1');
  return Buffer.concat([jpeg.subarray(0, 2), segment(0xe1, exif), segment(0xe1, xmp), segment(0xfe, Buffer.from('Shot at home')), jpeg.subarray(2)]);
}

/** APPn and COM markers before the first scan of a JPEG. */
function jpegMarkers(b: Buffer) {
  const out: number[] = [];
  let pos = 2;
  while (pos + 4 <= b.length && b[pos] === 0xff) {
    const marker = b[pos + 1];
    if (marker === 0xda) break;
    if ((marker >= 0xe0 && marker <= 0xef) || marker === 0xfe) out.push(marker);
    pos += 2 + b.readUInt16BE(pos + 2);
  }
  return out;
}

/** Nothing a phone wrote survives; `ai` says whether the one XMP packet is the AI marker. */
function expectClean(bytes: Buffer, ai: boolean, what: string) {
  for (const gone of ['Exif\0', 'TestCam', 'Berlin', 'Shot at home', '2026:05:04', 'photoshop'])
    expect(has(bytes, gone), `${what}: ${gone}`).toBe(false);
  if (bytes[0] === 0xff && bytes[1] === 0xd8) expect(jpegMarkers(bytes), what).toEqual(ai ? [0xe0, 0xe1] : [0xe0]);
  expect(has(bytes, 'http://ns.adobe.com/xap/1.0/'), `${what}: XMP`).toBe(ai);
  expect(has(bytes, AI), `${what}: AI marker`).toBe(ai);
  if (ai) expect(bytes.toString('latin1').match(/DigitalSourceType/g), what).toHaveLength(1);
}

/** The decrypted bytes behind an <img> (blob URL) or a CSS background (the thumb). */
async function shown(page: Page, img: Locator) {
  const urls = await img.evaluate((el: HTMLImageElement) => [el.currentSrc || el.src, (el.style.backgroundImage.match(/url\("(.*)"\)/) ?? [])[1]].filter(Boolean) as string[]);
  return Promise.all(urls.map(async (url) => Buffer.from(await page.evaluate(async (u) => Array.from(new Uint8Array(await (await fetch(u)).arrayBuffer())), url))));
}

async function attach(page: Page, file: { name: string; mimeType: string; buffer: Buffer }, kind: 'photo' | 'video') {
  await page.getByRole('button', { name: 'Create post', exact: true }).click();
  const composer = page.getByRole('form', { name: 'Create a post' });
  const chooser = page.waitForEvent('filechooser');
  await openPostAttachmentChooser(composer);
  await (await chooser).setFiles(file);
  await expect(composer.getByRole('img', { name: `${kind} uploaded` })).toBeVisible({ timeout: 60_000 });
  return composer;
}

async function audience(composer: Locator, name: 'Everyone' | 'People I’ve met') {
  await composer.getByRole('button', { name: /^Audience:/ }).click();
  await composer.getByRole('button', { name, exact: true }).click();
}

async function post(page: Page, composer: Locator, text: string) {
  await composer.getByRole('textbox', { name: 'Your post' }).fill(text);
  const posted = page.waitForResponse((r) => r.url() === API_URL + '/posts' && r.request().method() === 'POST');
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  const result = await (await posted).json();
  const row = page.locator('#main-content [data-pinned-post]');
  await expect(row).toContainText(text);
  // The row opens a media post in the viewer; its full card (Post options, the feed-size picture)
  // is on the own profile's Posts tab.
  const pin = await ownPostOnProfile(page, (await row.getAttribute('data-post-id'))!);
  return { pin, result };
}

async function download(page: Page, pin: Locator, label: string) {
  await pin.getByRole('button', { name: 'Post options' }).click();
  const saving = page.waitForEvent('download');
  await page.getByRole('menuitem', { name: label }).click();
  const file = await saving;
  return { name: file.suggestedFilename(), bytes: readFileSync((await file.path())!) };
}

async function ready(page: Page, label: string) {
  const a = account(label);
  await signUp(page, a);
  const cli = cliDevice();
  await cli.login(a.email);
  cli.run(['development-entitlement']);
  await page.goto('/#posts');
}

test('a photo is stored without its EXIF, GPS, camera, XMP or comment; Download and the export give the stored bytes', async ({ page }) => {
  test.setTimeout(240_000);
  await ready(page, 'metaphoto');
  const original = withPhoneMetadata(await drawn(page, '#1e78c8'));
  expect(has(original, 'TestCam') && has(original, 'Berlin')).toBe(true);
  const composer = await attach(page, { name: 'phone.jpg', mimeType: 'image/jpeg', buffer: original }, 'photo');
  await audience(composer, 'People I’ve met');
  const { pin } = await post(page, composer, 'Blue door, no metadata.');

  // Thumb and feed size as every viewer decrypts them.
  const img = pin.locator('img.post-media');
  await expect.poll(async () => (await shown(page, img)).length, { timeout: 30_000 }).toBe(2);
  for (const [i, bytes] of (await shown(page, img)).entries()) expectClean(bytes, false, ['feed', 'thumb'][i]);

  // Download: the full variant, the same stripped bytes.
  const saved = await download(page, pin, 'Download photo');
  expect(saved.name).toMatch(/^SocialHub photo \d{4}-\d\d-\d\d \d\d-\d\d\.jpg$/);
  expectClean(saved.bytes, false, 'download');
  expect(saved.bytes.equals(original)).toBe(false);

  // The data export carries the same file.
  await openSettings(page, 'Data: export and import');
  await page.getByRole('button', { name: 'Export my data' }).click();
  const exporting = page.getByRole('dialog', { name: 'Export my data' });
  const zipping = page.waitForEvent('download');
  await exporting.getByRole('button', { name: 'Export', exact: true }).click();
  const zip = await readZip(new Blob([readFileSync((await (await zipping).path())!)]));
  const media = [...zip.entries()].filter(([path]) => path.startsWith('media/server-posts/'));
  expect(media).toHaveLength(1);
  expect(Buffer.from(media[0][1]).equals(saved.bytes)).toBe(true);
});

test('an AI-generated public photo carries only the IPTC Digital Source Type marker', async ({ page }) => {
  test.setTimeout(240_000);
  await ready(page, 'metaai');
  // The mock check scores a mostly cyan picture as AI-generated.
  const composer = await attach(page, { name: 'sky.jpg', mimeType: 'image/jpeg', buffer: withPhoneMetadata(await drawn(page, '#00ffff')) }, 'photo');
  await audience(composer, 'Everyone');
  const tile = composer.getByRole('list', { name: 'Attachments' }).getByRole('listitem').first();
  // Checked at Post, never while drafting (docs/specs/posting.md, owner 19 Dec): no label yet.
  await expect(composer.getByRole('img', { name: 'photo uploaded' })).toBeVisible({ timeout: 60_000 });
  await expect(tile.locator('[data-ai-check]')).toHaveCount(0);
  const { pin, result } = await post(page, composer, 'Neon sky, labelled.');
  expect(result.moderation.ai_detection_calls).toBe(0);
  await expect(pin.locator('[data-media-badge="ai"]').first()).toBeVisible({ timeout: 30_000 });

  const img = pin.locator('img.post-media');
  await expect.poll(async () => (await shown(page, img)).length, { timeout: 30_000 }).toBe(2);
  for (const [i, bytes] of (await shown(page, img)).entries()) expectClean(bytes, true, ['feed', 'thumb'][i]);
  const saved = await download(page, pin, 'Download photo');
  expectClean(saved.bytes, true, 'download');
});

test('IPTC AI edits in the original bypass the detector and publish clean bytes @phone', async ({ page }, testInfo) => {
  test.setTimeout(240_000);
  await ready(page, 'metadeclared');
  let checks = 0;
  page.on('request', (request) => { if (request.url() === API_URL + '/media/ai-check') checks++; });
  const image = withPhoneMetadata(await drawn(page, '#1e78c8'));
  const packet = Buffer.from('http://ns.adobe.com/xap/1.0/\0'
    + '<rdf:Description xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" '
    + 'xmlns:p="http://iptc.org/std/Iptc4xmpExt/2008-02-29/" '
    + 'p:DigitalSourceType="https://cv.iptc.org/newscodes/digitalsourcetype/compositeWithTrainedAlgorithmicMedia"/>');
  const original = Buffer.concat([image.subarray(0, 2), segment(0xe1, packet), image.subarray(2)]);
  const composer = await attach(page, { name: 'edited.jpg', mimeType: 'image/jpeg', buffer: original }, 'photo');
  await audience(composer, 'Everyone');
  await expect(composer.locator('[data-ai-check="ai"]')).toBeVisible();
  await page.screenshot({path: testInfo.outputPath('provenance-composer.png')});
  const { pin, result } = await post(page, composer, 'Blue door, generatively edited.');
  expect(checks).toBe(0);
  expect(result.moderation.ai_detection_calls).toBe(0);
  await expect(pin.locator('[data-media-badge="ai"]').first()).toBeVisible();
  await page.screenshot({path: testInfo.outputPath('provenance-published.png')});
  expectClean((await download(page, pin, 'Download photo')).bytes, false, 'declared photo');
});

/** The fixture video with a capture date, a location, a camera make and a day in its header. */
function phoneVideo() {
  const b = Buffer.from(readFileSync(new URL('../fixtures/video/h264.mp4', import.meta.url)));
  const box = (from: number, to: number, kind: string) => {
    for (let pos = from; pos + 8 <= to; pos += b.readUInt32BE(pos)) if (b.toString('latin1', pos + 4, pos + 8) === kind) return pos;
    throw new Error(`no ${kind}`);
  };
  const moov = box(0, b.length, 'moov');
  const end = moov + b.readUInt32BE(moov);
  const mvhd = box(moov + 8, end, 'mvhd');
  b.writeUInt32BE(0xe1234567, mvhd + 12);
  b.writeUInt32BE(0xe1234568, mvhd + 16);
  const udta = box(moov + 8, end, 'udta');
  const size = b.readUInt32BE(udta);
  const item = (kind: string, text: string) => {
    const body = Buffer.concat([Buffer.from([0, text.length, 0x15, 0xc7]), Buffer.from(text, 'latin1')]);
    return Buffer.concat([Buffer.from([0, 0, 0, body.length + 8]), Buffer.from(kind, 'latin1'), body]);
  };
  const items = Buffer.concat([item('\xa9xyz', '+52.5200+013.4050/'), item('\xa9mak', 'TestCam'), item('\xa9day', '2026-05-04T10:00:00Z')]);
  const filler = size - 8 - items.length;
  expect(filler).toBeGreaterThanOrEqual(8);
  const pad = Buffer.concat([Buffer.from([0, 0, 0, filler]), Buffer.from('free'), Buffer.alloc(filler - 8)]);
  Buffer.concat([Buffer.from([0, 0, 0, size]), Buffer.from('udta'), items, pad]).copy(b, udta);
  return b;
}

test('a video is stored without its capture date, location or camera', async ({ page }) => {
  test.setTimeout(240_000);
  await ready(page, 'metavideo');
  const original = phoneVideo();
  for (const there of ['+52.5200', 'TestCam', '2026-05-04']) expect(has(original, there)).toBe(true);
  const composer = await attach(page, { name: 'clip.mp4', mimeType: 'video/mp4', buffer: original }, 'video');
  await audience(composer, 'People I’ve met');
  const { pin } = await post(page, composer, 'A clip without a place.');
  const saved = await download(page, pin, 'Download video');
  expect(saved.name).toMatch(/^SocialHub video .*\.mp4$/);
  for (const gone of ['+52.5200', 'TestCam', '2026-05-04', '\xa9xyz', '\xa9mak', 'Lavf'])
    expect(has(saved.bytes, gone), gone).toBe(false);
  expect(has(saved.bytes, [0xe1, 0x23, 0x45, 0x67])).toBe(false);
  // The movie header's creation and modification times are zero.
  const mvhd = saved.bytes.indexOf('mvhd', 0, 'latin1');
  expect(mvhd).toBeGreaterThan(0);
  const version = saved.bytes[mvhd + 4];
  expect(saved.bytes.subarray(mvhd + 8, mvhd + 8 + (version === 1 ? 16 : 8)).every((x) => x === 0)).toBe(true);
  expect(has(saved.bytes, 'http://ns.adobe.com/xap/1.0/')).toBe(false);
  // The poster the card shows is clean too.
  const img = pin.locator('img.post-media');
  await expect.poll(async () => (await shown(page, img)).length, { timeout: 30_000 }).toBeGreaterThan(0);
  for (const bytes of await shown(page, img)) expectClean(bytes, false, 'poster');
});
