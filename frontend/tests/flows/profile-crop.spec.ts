import { expect, test, type Locator, type Page } from '@playwright/test';

// Crop before upload (docs/specs/profile-images.md "Crop before upload", owner request of
// 5 Dec 2026), on the fixture app with the test stand-in for the real uploads
// (src/lib/backend/test-profile-media.ts): the picture and background editors, only the cropped
// sizes leave the device without EXIF, and the circle, header and full screen show that crop.
// The real server path runs in tests/real/profile-images.spec.ts and profile-backgrounds.spec.ts.

const segment = (marker: number, data: Buffer) => Buffer.concat([Buffer.from([0xff, marker, (data.length + 2) >> 8, (data.length + 2) & 0xff]), data]);
/** EXIF as a phone writes it: a camera make and a GPS latitude. */
function withExif(jpeg: Buffer) {
  const tiff = Buffer.alloc(64);
  tiff.write('II*\0', 0, 'latin1');
  tiff.writeUInt32LE(8, 4);
  tiff.writeUInt16LE(2, 8);
  tiff.writeUInt16LE(0x010f, 10); tiff.writeUInt16LE(2, 12); tiff.writeUInt32LE(8, 14); tiff.writeUInt32LE(38, 18);
  tiff.writeUInt16LE(0x8825, 22); tiff.writeUInt16LE(4, 24); tiff.writeUInt32LE(1, 26); tiff.writeUInt32LE(46, 30);
  tiff.writeUInt32LE(0, 34);
  tiff.write('TestCam\0', 38, 'latin1');
  tiff.writeUInt16LE(1, 46);
  tiff.writeUInt16LE(1, 48); tiff.writeUInt16LE(2, 50); tiff.writeUInt32LE(2, 52); tiff.write('N\0', 56, 'latin1');
  tiff.writeUInt32LE(0, 60);
  return Buffer.concat([jpeg.subarray(0, 2), segment(0xe1, Buffer.concat([Buffer.from('Exif\0\0', 'latin1'), tiff])), jpeg.subarray(2)]);
}

/**
 * A generated 2400 × 1600 JPEG with EXIF: columns red | yellow | blue (picture) or rows green
 * over purple (background), so where a crop landed shows in its colours.
 */
async function photo(page: Page, kind: 'columns' | 'rows') {
  const data = await page.evaluate((kind) => {
    const canvas = document.createElement('canvas');
    canvas.width = 2400;
    canvas.height = 1600;
    const g = canvas.getContext('2d')!;
    const fill = (color: string, x: number, y: number, w: number, h: number) => { g.fillStyle = color; g.fillRect(x, y, w, h); };
    if (kind === 'columns') { fill('rgb(220,40,40)', 0, 0, 800, 1600); fill('rgb(230,200,40)', 800, 0, 800, 1600); fill('rgb(40,80,220)', 1600, 0, 800, 1600); }
    else { fill('rgb(40,170,70)', 0, 0, 2400, 800); fill('rgb(130,40,160)', 0, 800, 2400, 800); }
    return canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
  }, kind);
  const buffer = withExif(Buffer.from(data, 'base64'));
  expect(buffer.includes(Buffer.from('TestCam'))).toBe(true);
  return { name: `${kind}.jpg`, mimeType: 'image/jpeg', buffer };
}

type Decoded = { width: number; height: number; exif: boolean; centre: number[] };
/** Every upload the device made, decoded: sizes, EXIF and the centre colour. */
async function uploads(page: Page): Promise<Record<string, Decoded>[]> {
  return page.evaluate(async () => {
    const list = (window as unknown as { __socialhubProfileUploads?: Record<string, unknown>[] }).__socialhubProfileUploads ?? [];
    const decode = async (blob: Blob) => {
      const bitmap = await createImageBitmap(blob);
      const canvas = new OffscreenCanvas(bitmap.width, bitmap.height);
      const g = canvas.getContext('2d')!;
      g.drawImage(bitmap, 0, 0);
      const centre = [...g.getImageData(Math.floor(bitmap.width / 2), Math.floor(bitmap.height / 2), 1, 1).data].slice(0, 3);
      const text = new TextDecoder('latin1').decode(new Uint8Array(await blob.arrayBuffer()));
      return { width: bitmap.width, height: bitmap.height, exif: text.includes('Exif') || text.includes('TestCam'), centre };
    };
    const out: Record<string, Decoded>[] = [];
    for (const upload of list) {
      const decoded: Record<string, Decoded> = {};
      for (const [key, value] of Object.entries(upload)) if (value instanceof Blob) decoded[key] = await decode(value);
      out.push(decoded);
    }
    return out;
  });
}

/** The decoded size and centre colour of a shown picture. */
async function shown(image: Locator) {
  await expect.poll(() => image.evaluate((el: HTMLImageElement) => el.complete && el.naturalWidth > 0)).toBe(true);
  return image.evaluate(async (el: HTMLImageElement) => {
    const bitmap = await createImageBitmap(await (await fetch(el.currentSrc || el.src)).blob());
    const canvas = new OffscreenCanvas(bitmap.width, bitmap.height);
    const g = canvas.getContext('2d')!;
    g.drawImage(bitmap, 0, 0);
    return { width: bitmap.width, height: bitmap.height, centre: [...g.getImageData(Math.floor(bitmap.width / 2), Math.floor(bitmap.height / 2), 1, 1).data].slice(0, 3) };
  });
}
const near = (actual: number[], expected: number[]) => actual.every((v, i) => Math.abs(v - expected[i]) < 30);
const BLUE = [40, 80, 220];
const GREEN = [40, 170, 70];

async function ownProfile(page: Page) {
  await page.addInitScript(() => { (window as unknown as { __socialhubProfileMedia: boolean }).__socialhubProfileMedia = true; });
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  return page.getByRole('region', { name: 'Profile details' });
}

test('profile picture: square crop with the circle, only the crop in three sizes, the same crop in the circle and full screen', async ({ page }, info) => {
  const details = await ownProfile(page);
  await details.getByRole('button', { name: 'Change profile pictures' }).click();
  const viewer = page.getByRole('dialog', { name: 'Profile pictures' });
  await viewer.getByLabel('Choose a private photo').setInputFiles(await photo(page, 'columns'));

  // The editor: a square frame with the circle inside it, everything outside dimmed.
  const editor = viewer.getByRole('group', { name: 'Crop your private photo' });
  await expect(editor).toBeVisible();
  await expect(editor).toHaveAttribute('data-shape', 'picture');
  for (const overlay of ['outside', 'square', 'circle', 'circle-corners']) await expect(editor.locator(`[data-overlay="${overlay}"]`)).toHaveCount(1);
  const square = await editor.locator('[data-overlay="square"]').evaluate((el: SVGGraphicsElement) => { const b = el.getBBox(); return { width: b.width, height: b.height }; });
  expect(Math.abs(square.width - square.height)).toBeLessThan(1);
  const circle = await editor.locator('[data-overlay="circle"]').evaluate((el: SVGGraphicsElement) => { const b = el.getBBox(); return { width: b.width, height: b.height }; });
  expect(Math.abs(circle.width - square.width)).toBeLessThan(1);
  // The whole picture shows (dimmed) beyond the frame: it is wider than the square.
  await expect(editor.locator('img')).toBeVisible();
  const picture = await editor.locator('img').boundingBox();
  expect(picture!.width).toBeGreaterThan(square.width * 1.4);
  await page.screenshot({ path: info.outputPath('picture-editor.png') });

  // Zoom to 200 % and move the crop to the right edge (the blue column).
  await editor.dblclick();
  await expect(editor).toHaveAttribute('data-zoom', '2');
  await editor.focus();
  for (let i = 0; i < 6; i++) await page.keyboard.press('Shift+ArrowRight');
  await expect(editor).toHaveAttribute('data-x', '1');
  await viewer.getByRole('button', { name: 'Use this photo' }).click();
  await expect(viewer.getByRole('status')).toHaveText('Saved.');

  // Only the crop left the device: 160, then medium and large at the crop's own 800 px (zoom 2 of a 1600 px
  // square), square, blue in the middle, without EXIF; nothing has the original's size.
  const sent = await uploads(page);
  expect(sent).toHaveLength(1);
  expect(Object.fromEntries(Object.entries(sent[0]).map(([k, v]) => [k, [v.width, v.height]]))).toEqual({ small: [160, 160], medium: [800, 800], large: [800, 800] });
  for (const size of Object.values(sent[0])) {
    expect(size.exif).toBe(false);
    expect(near(size.centre, BLUE), `centre ${size.centre}`).toBe(true);
  }

  // Full screen: the large size of the same crop.
  const full = await shown(viewer.getByRole('img', { name: 'Your private photo' }));
  expect([full.width, full.height]).toEqual([800, 800]);
  expect(near(full.centre, BLUE)).toBe(true);
  await page.screenshot({ path: info.outputPath('picture-full-screen.png') });

  // Reposition opens the same editor on the saved crop; Cancel keeps it.
  await viewer.getByRole('button', { name: 'Reposition private photo' }).click();
  await expect(viewer.getByRole('group', { name: 'Crop your private photo' })).toBeVisible();
  await expect(viewer.getByRole('button', { name: 'Save position' })).toBeVisible();
  expect((await shown(viewer.getByRole('group', { name: 'Crop your private photo' }).locator('img'))).width).toBe(800);
  await viewer.getByRole('button', { name: 'Cancel' }).click();
  // Replace opens it too.
  await viewer.getByLabel('Choose a private photo').setInputFiles(await photo(page, 'columns'));
  await expect(viewer.getByRole('group', { name: 'Crop your private photo' })).toBeVisible();
  await expect(viewer.getByRole('button', { name: 'Use this photo' })).toBeVisible();
  await viewer.getByRole('button', { name: 'Cancel' }).click();
  await viewer.getByRole('button', { name: 'Close', exact: true }).click();

  // The profile circle: the medium size of the same crop.
  const portrait = await shown(details.locator('img.portrait'));
  expect([portrait.width, portrait.height]).toEqual([800, 800]);
  expect(near(portrait.centre, BLUE)).toBe(true);
  expect(await uploads(page)).toHaveLength(1);
});

test('background: wide crop with the header curve, only the crop in its two sizes, the same crop in the header and full screen', async ({ page }, info) => {
  const details = await ownProfile(page);
  await details.getByRole('button', { name: 'Change background' }).click();
  const sheet = page.getByRole('dialog', { name: 'Backgrounds' });
  await sheet.getByLabel('Choose a private background').setInputFiles(await photo(page, 'rows'));

  const editor = sheet.getByRole('group', { name: 'Crop your private background' });
  await expect(editor).toBeVisible();
  await expect(editor).toHaveAttribute('data-shape', 'header');
  for (const overlay of ['outside', 'frame', 'curve', 'curve-corners']) await expect(editor.locator(`[data-overlay="${overlay}"]`)).toHaveCount(1);
  const frame = await editor.locator('[data-overlay="frame"]').evaluate((el: SVGGraphicsElement) => { const b = el.getBBox(); return { width: b.width, height: b.height }; });
  expect(frame.width / frame.height).toBeCloseTo(390 / 247, 1);
  await page.screenshot({ path: info.outputPath('background-editor.png') });

  // 150 %, moved to the top (the green rows).
  await sheet.getByRole('slider', { name: 'Crop your private background zoom' }).fill('150');
  await editor.focus();
  for (let i = 0; i < 6; i++) await page.keyboard.press('Shift+ArrowUp');
  await expect(editor).toHaveAttribute('data-y', '0');
  await sheet.getByRole('button', { name: 'Use this picture' }).click();

  // Saved: the sheet shows it full screen, the same crop the header shows.
  const viewer = page.getByRole('dialog', { name: 'Backgrounds' });
  const full = await shown(viewer.getByRole('img', { name: 'Your profile background' }));
  expect([full.width, full.height]).toEqual([1600, 1013]);
  expect(near(full.centre, GREEN)).toBe(true);
  await page.screenshot({ path: info.outputPath('background-full-screen.png') });

  // Header 1600 × 1013 (the crop: a 2400 × 1520 header shape at 150 %), card ≈1024 high but
  // never upscaled: the crop's own 1600 × 1013.
  const sent = await uploads(page);
  expect(sent).toHaveLength(1);
  const { header, card } = sent[0];
  expect([header.width, header.height]).toEqual([1600, 1013]);
  expect([card.width, card.height]).toEqual([1600, 1013]);
  for (const size of [header, card]) {
    expect(size.exif).toBe(false);
    expect(near(size.centre, GREEN), `centre ${size.centre}`).toBe(true);
  }
  await viewer.getByRole('button', { name: 'Close', exact: true }).click();
  await expect(viewer).toHaveCount(0);

  // The header shows that picture as it is (no further crop).
  const headerImage = details.locator('.header-bg img');
  const inHeader = await shown(headerImage);
  expect([inHeader.width, inHeader.height]).toEqual([1600, 1013]);
  expect(await headerImage.getAttribute('style')).not.toContain('scale(');
  await page.screenshot({ path: info.outputPath('background-header.png') });
  await details.getByRole('button', { name: 'Change background' }).click();
  expect((await shown(viewer.getByRole('img', { name: 'Your profile background' }))).width).toBe(1600);

  // Reposition: the same editor on the saved crop; saving uploads a new crop of it.
  await viewer.getByRole('button', { name: 'Edit background' }).click();
  const edit = page.getByRole('dialog', { name: 'Backgrounds' });
  await edit.getByRole('button', { name: 'Reposition private background' }).click();
  const again = edit.getByRole('group', { name: 'Crop your private background' });
  await expect(again).toBeVisible();
  expect((await shown(again.locator('img'))).width).toBe(1600);
  await edit.getByRole('slider', { name: 'Crop your private background zoom' }).fill('200');
  await edit.getByRole('button', { name: 'Save position' }).click();
  await expect(edit.locator('.profile-background-picker.private').getByRole('status')).toHaveText('Saved.');
  const second = (await uploads(page))[1];
  // Half of the saved crop (zoom 2 of it): ≈800 × 506.
  expect(second.header.width).toBe(800);
  expect(Math.abs(second.header.height - 506)).toBeLessThanOrEqual(1);
});

test('older backgrounds stored whole: full screen shows the header crop, not the whole picture', async ({ page }) => {
  await page.goto('/#people');
  // A demo person's cover is stored whole with a centred crop, like a background saved before 5 Dec 2026.
  const cards = page.getByRole('button', { name: /^View .*'s profile/ });
  await expect(cards.first()).toBeVisible();
  const details = page.getByRole('region', { name: 'Profile details' });
  let found = false;
  for (let i = 0; i < Math.min(8, await cards.count()) && !found; i++) {
    await cards.nth(i).click();
    found = await details.locator('.header-bg[data-has-background] img').count() > 0;
    if (!found) await page.goBack();
  }
  expect(found, 'a demo person with a cover').toBe(true);
  const cover = await shown(details.locator('.header-bg img'));
  await details.getByRole('button', { name: 'View profile background' }).click();
  const viewer = page.getByRole('dialog', { name: 'Profile background' });
  const full = await shown(viewer.getByRole('img'));
  expect(full.width / full.height).toBeCloseTo(390 / 247, 1);
  expect(full.width).toBeLessThanOrEqual(cover.width);
});
