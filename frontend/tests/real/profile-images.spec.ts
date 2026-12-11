import { expect, test, type Page } from '@playwright/test';
import { acceptProfileSheet, account, cliDevice, guestName, opened, signUp, startSignUp, type Account, openAccount } from './backend';
import { API_URL } from '../../playwright.real.config';

// Profile images against the real server (WASM core). The E2B stack runs the server with mock
// moderation, mock AI detection and mock CSAM matching, which read generated colour markers:
// a block of rgb(224,172,105) covering ≥ 10 % of the picture is a "face", a mostly cyan picture
// is "AI generated". Every picture here is drawn on a canvas in the page (nothing sexual).

const NO_FACE_TEXT = 'We couldn’t clearly see a face. Your private photo should show you, so people you’ve met can recognise you.';

test.beforeEach(async ({ context }) => {
  // Only test routing swaps the worker for the generated colour fixtures in this file. The
  // component worker test runs the pinned inference libraries without this route.
  await context.route(/\/assets\/private-photo-check-[\w-]+\.js$/, route => route.fulfill({
    contentType: 'application/javascript',
    body: `
      self.onmessage = async ({ data: { id, photo } }) => {
        const bitmap = await createImageBitmap(photo);
        const canvas = new OffscreenCanvas(1, 1);
        const drawing = canvas.getContext("2d");
        drawing.drawImage(bitmap, Math.floor(bitmap.width / 2), Math.floor(bitmap.height / 2), 1, 1, 0, 0, 1, 1);
        const [red, green, blue] = drawing.getImageData(0, 0, 1, 1).data;
        bitmap.close();
        const face = red > green + 25 && green > blue + 25;
        self.postMessage({ id, result: face ? "passed" : "image_no_face" });
      };
    `,
  }));
});

type Kind = 'face' | 'face2' | 'plain' | 'cyan' | 'landscape';
/** A generated JPEG (quality 0.95, so the marker colours survive), 800×1000 times `scale`. */
async function picture(page: Page, kind: Kind, scale = 1) {
  const data = await page.evaluate(([kind, scale]) => {
    const canvas = document.createElement('canvas');
    canvas.width = 800;
    canvas.height = 1000;
    const g = canvas.getContext('2d')!;
    if (kind === 'cyan') {
      g.fillStyle = 'rgb(0,255,255)';
      g.fillRect(0, 0, 800, 1000);
      g.fillStyle = 'rgb(40,60,90)';
      g.fillRect(0, 850, 800, 150);
    } else if (kind === 'landscape') {
      g.fillStyle = 'rgb(240,184,128)';
      g.fillRect(0, 0, 800, 1000);
      g.fillStyle = 'rgb(111,143,90)';
      g.fillRect(0, 600, 800, 400);
      g.fillStyle = 'rgb(69,102,62)';
      g.fillRect(0, 800, 800, 200);
    } else {
      g.fillStyle = kind === 'face2' ? 'rgb(100,50,160)' : 'rgb(90,150,210)';
      g.fillRect(0, 0, 800, 1000);
      if (kind === 'face' || kind === 'face2') {
        // ≈20 % of the area, centred.
        g.fillStyle = 'rgb(224,172,105)';
        g.fillRect(222, 276, 356, 448);
      }
    }
    if (scale === 1) return canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
    const big = document.createElement('canvas');
    big.width = 800 * scale;
    big.height = 1000 * scale;
    big.getContext('2d')!.drawImage(canvas, 0, 0, big.width, big.height);
    return big.toDataURL('image/jpeg', 0.95).split(',')[1];
  }, [kind, scale] as const);
  return { name: `${kind}.jpg`, mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}

async function choose(page: Page, scope: ReturnType<Page['getByRole']>, label: string, kind: Kind, scale = 1) {
  await scope.getByLabel(label).setInputFiles(await picture(page, kind, scale));
  await expect(scope.getByRole('img', { name: label.replace('Choose a ', 'Your ') })).toBeVisible();
  await scope.getByRole('button', { name: 'Use this photo' }).click();
}

/** A generated avatar (lib/generated-avatar.ts): an SVG data URL of version 1. */
const GENERATED = /^data:image\/svg\+xml;charset=utf-8,.*generated-v1/;

async function connections(page: Page) {
  await openAccount(page);
  const sheet = page.getByRole('dialog', { name: 'Account' });
  await sheet.getByText('Connections and sharing', { exact: true }).click();
  return sheet;
}
async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  const sending = await connections(sender);
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  const receiving = await connections(recipient);
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}

test('signup photos: rejections, a private and a public photo, edit profile and a connection sees it', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const a = account('photos');
  await startSignUp(page, a);
  const imageChecks: { url: string; body: Record<string, unknown> }[] = [];
  page.on('request', request => {
    if (request.method() === 'POST' && /\/images\/(?:private-)?check$/.test(request.url())) {
      imageChecks.push({ url: request.url(), body: request.postDataJSON() });
    }
  });

  // Step 1: the private name with the private photo, checked once before it is saved.
  const first = page.getByRole('dialog', { name: 'Introduce yourself' });
  await expect(first).toBeVisible();
  await expect(first.getByText('Checked on this device, then end-to-end encrypted. Only people you’ve met can see it.')).toBeVisible();
  await first.getByRole('textbox', { name: 'Private name' }).fill(a.username);

  await choose(page, first, 'Choose a private photo', 'plain');
  await expect(first.getByRole('alert')).toHaveText(NO_FACE_TEXT, { timeout: 30_000 });

  await choose(page, first, 'Choose a private photo', 'face');
  await expect(first.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible({ timeout: 30_000 });
  await expect(first.getByRole('alert')).toHaveCount(0);
  expect(imageChecks).toEqual([{
    url: API_URL + '/images/private-check',
    body: { evidence: null, sha256s: Array.from({ length: 3 }, () => expect.stringMatching(/^[a-f0-9]{64}$/)) },
  }]);
  await page.screenshot({ path: info.outputPath('signup-private-photo.png') });
  await first.getByRole('button', { name: 'Continue' }).click();

  // Step 2: the public photo (a landscape: no face needed).
  const second = page.getByRole('dialog', { name: 'Add a public photo' });
  await choose(page, second, 'Choose a public photo', 'landscape');
  await expect(second.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible({ timeout: 30_000 });
  await page.screenshot({ path: info.outputPath('signup-public-photo.png') });
  await second.getByRole('button', { name: 'Continue' }).click();
  await expect(second).toHaveCount(0);
  await page.getByRole('dialog', { name: 'Add a background' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'What are you into?' }).getByRole('button', { name: 'Skip for now' }).click();
  await page.getByRole('dialog', { name: 'Add your people' }).getByRole('button', { name: 'Skip for now' }).click();

  // The own avatar shows the private photo (decrypted on this device).
  const own = page.getByRole('button', { name: 'Your profile', exact: true });
  await expect(own.locator('img')).toHaveAttribute('src', /^blob:/, { timeout: 30_000 });

  // The picture sheet (no Edit profile button since 5 Dec 2026): both photos are there; the
  // public one can be removed and added again.
  await own.click();
  const details = page.getByRole('region', { name: 'Profile details' });
  await expect(details.getByRole('img', { name: a.username })).toHaveAttribute('src', /^blob:/);
  await expect(details.getByRole('button', { name: 'Edit profile' })).toHaveCount(0);
  await details.getByRole('button', { name: 'Change profile pictures' }).click();
  const edit = page.getByRole('dialog').filter({ has: page.getByRole('group', { name: 'Picture audience' }) });
  const audience = edit.getByRole('group', { name: 'Picture audience' });
  await audience.getByRole('button', { name: 'Private', exact: true }).click();
  await expect(edit.getByRole('img', { name: 'Your private photo' })).toBeVisible({ timeout: 30_000 });
  await audience.getByRole('button', { name: 'Public', exact: true }).click();
  await expect(edit.getByRole('img', { name: 'Your public photo' })).toBeVisible({ timeout: 30_000 });
  await edit.getByRole('button', { name: 'Remove public photo' }).click();
  await expect(edit.getByRole('img', { name: 'Your public photo' })).toHaveCount(0, { timeout: 30_000 });
  await choose(page, edit, 'Choose a public photo', 'landscape');
  await expect(edit.getByRole('img', { name: 'Your public photo' })).toBeVisible();
  await expect(edit.getByRole('button', { name: 'Remove public photo' })).toBeVisible({ timeout: 30_000 });
  await page.screenshot({ path: info.outputPath('edit-profile-photos.png') });
  await edit.getByRole('button', { name: 'Close', exact: true }).first().click();

  // A connection sees the private photo (decrypted and verified against the check on their device).
  const b = account('viewer');
  const other = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  try {
    await signUp(other, b);
    // Finding people by username needs a validated paid profile; development servers grant it.
    for (const person of [a, b]) {
      const cli = cliDevice();
      await cli.login(person.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, other, a, b);
    await other.goto('/#people');
    const card = other.getByRole('button', { name: new RegExp(`^View ${a.username}'s profile`) }).first();
    await expect(card.locator('img.portrait')).toHaveAttribute('src', /^blob:/, { timeout: 60_000 });
    // People cards show the medium size (docs/specs/profile-images.md "Sizes"): ≈1024 px short
    // edge, here the whole 800 px square crop (never upscaled).
    await expect.poll(() => naturalWidth(card.locator('img.portrait')), { timeout: 60_000 }).toBe(800);
    await other.screenshot({ path: info.outputPath('connection-sees-photo.png') });
  } finally {
    await other.close();
  }
});

test('a guest has no profile photo controls', async ({ page }) => {
  await page.goto('/#people');
  await opened(page);
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  await acceptProfileSheet(page, guestName('nophoto'));
  const details = page.getByRole('region', { name: 'Profile details' });
  // No photo: the generated avatar of the guest's public key (docs/specs/generated-avatars.md).
  await expect(details.locator('img.portrait')).toHaveAttribute('src', GENERATED);
  await expect(details.locator('.person-glyph')).toHaveCount(0);
  // No Edit profile button and no picture controls; the private name is edited in About me.
  await expect(details.getByRole('button', { name: 'Edit profile' })).toHaveCount(0);
  await expect(details.getByRole('button', { name: 'Change profile pictures' })).toHaveCount(0);
  await expect(details.locator('[data-edit-badge]')).toHaveCount(0);
  await details.getByRole('tab', { name: 'About me', exact: true }).click();
  await expect(page.getByTestId('name-private')).toBeVisible();
  await expect(page.getByTestId('name-public')).toHaveCount(0);
  await expect(page.getByLabel(/Choose a (private|public) photo/)).toHaveCount(0);
  await expect(page.locator('.profile-image-picker')).toHaveCount(0);
});

test('without a photo a connection sees the generated avatar, then the private photo once it is set', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const a = account('genava');
  const b = account('genavb');
  await signUp(page, a);
  // A's own avatar: generated from A's public signing key on A's device.
  const own = page.getByRole('button', { name: 'Your profile', exact: true });
  await expect(own.locator('img')).toHaveAttribute('src', GENERATED, { timeout: 30_000 });
  const ownSrc = (await own.locator('img').getAttribute('src'))!;
  await own.click();
  await expect(page.getByRole('region', { name: 'Profile details' }).getByRole('img', { name: a.username })).toHaveAttribute('src', ownSrc);
  await page.screenshot({ path: info.outputPath('own-generated-avatar.png') });

  const other = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  try {
    await signUp(other, b);
    const bOwn = (await other.getByRole('button', { name: 'Your profile', exact: true }).locator('img').getAttribute('src'))!;
    expect(bOwn).toMatch(GENERATED);
    expect(bOwn, 'different keys draw different avatars').not.toBe(ownSrc);
    for (const person of [a, b]) {
      const cli = cliDevice();
      await cli.login(person.email);
      cli.run(['development-entitlement']);
    }
    await connect(page, other, a, b);
    // B's device draws exactly the same picture from the same public key.
    await other.goto('/#people');
    const card = other.getByRole('button', { name: new RegExp(`^View ${a.username}'s profile`) }).first();
    await expect(card.locator('img.portrait')).toHaveAttribute('src', ownSrc, { timeout: 60_000 });
    await card.click();
    await expect(other.getByRole('region', { name: 'Profile details' }).getByRole('img', { name: a.username })).toHaveAttribute('src', ownSrc);
    await other.screenshot({ path: info.outputPath('connection-sees-generated-avatar.png') });

    // A sets a private photo: it replaces the generated avatar for A and for A's connection.
    await page.goto('/#people');
    await page.getByRole('button', { name: 'Your profile', exact: true }).click();
    const details = page.getByRole('region', { name: 'Profile details' });
    await details.getByRole('button', { name: 'Change profile pictures' }).click();
    const edit = page.getByRole('dialog').filter({ has: page.getByRole('group', { name: 'Picture audience' }) });
    await edit.getByRole('group', { name: 'Picture audience' }).getByRole('button', { name: 'Private', exact: true }).click();
    await choose(page, edit, 'Choose a private photo', 'face');
    await expect(edit.getByRole('button', { name: 'Remove private photo' })).toBeVisible({ timeout: 30_000 });
    await edit.getByRole('button', { name: 'Close', exact: true }).first().click();
    await expect(details.getByRole('img', { name: a.username })).toHaveAttribute('src', /^blob:/, { timeout: 30_000 });
    // The top-bar button is hidden while the own profile is open; back on People it shows the photo.
    await page.goto('/#people');
    await expect(page.getByRole('button', { name: 'Your profile', exact: true }).locator('img')).toHaveAttribute('src', /^blob:/, { timeout: 30_000 });

    const peerPicture = other.getByRole('region', { name: 'Profile details' }).getByRole('img', { name: a.username });
    await expect(peerPicture).toHaveAttribute('src', /^blob:/, { timeout: 30_000 });
    const firstPhoto = await peerPicture.getAttribute('src');

    await page.getByRole('button', { name: 'Your profile', exact: true }).click();
    await details.getByRole('button', { name: 'Change profile pictures' }).click();
    const viewer = page.getByRole('dialog', { name: 'Profile pictures' });
    await choose(page, viewer, 'Choose a private photo', 'face2');
    await expect(viewer.getByRole('status')).toContainText('Saved.', { timeout: 30_000 });
    await expect(peerPicture).toHaveAttribute('src', /^blob:/);
    await expect(peerPicture).not.toHaveAttribute('src', firstPhoto!, { timeout: 30_000 });
    await other.screenshot({ path: info.outputPath('connection-sees-replaced-photo.png') });
  } finally {
    await other.close();
  }
});

/** The decoded width of an image (0 until it has loaded). */
function naturalWidth(image: ReturnType<Page['locator']>) {
  return image.evaluate((element) => (element as HTMLImageElement).complete ? (element as HTMLImageElement).naturalWidth : 0);
}

test('three sizes: each place loads the size it needs, also after a reload', async ({ page }, info) => {
  test.setTimeout(180_000);
  const a = account('sizes');
  await signUp(page, a);
  // A 1600×2000 private photo, cropped to its 1600 px square: small 160, medium 1024, large 1600
  // (never upscaled).
  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  const details = page.getByRole('region', { name: 'Profile details' });
  await details.getByRole('button', { name: 'Change profile pictures' }).click();
  let viewer = page.getByRole('dialog', { name: 'Profile pictures' });
  await choose(page, viewer, 'Choose a private photo', 'face', 2);
  await expect(viewer.getByRole('status')).toContainText('Saved.', { timeout: 30_000 });
  const full = viewer.getByRole('img', { name: 'Your private photo' });
  await expect.poll(() => naturalWidth(full)).toBe(1600);
  // There is never an "upload again" hint (older pictures get their sizes in the background).
  await expect(viewer.getByText(/Upload your picture again/)).toHaveCount(0);
  await viewer.getByRole('button', { name: 'Close', exact: true }).click();

  for (const round of ['saved', 'reloaded']) {
    if (round === 'reloaded') {
      // From the server: the own avatar (small) and full screen (large).
      await page.reload();
      await opened(page);
    }
    await page.goto('/#people');
    const own = page.getByRole('button', { name: 'Your profile', exact: true }).locator('img');
    await expect.poll(() => naturalWidth(own), { timeout: 30_000 }).toBe(160);
    await page.getByRole('button', { name: 'Your profile', exact: true }).click();
    await details.getByRole('button', { name: 'Change profile pictures' }).click();
    viewer = page.getByRole('dialog', { name: 'Profile pictures' });
    await expect.poll(() => naturalWidth(viewer.getByRole('img', { name: 'Your private photo' })), { timeout: 30_000 }).toBe(1600);
    await page.screenshot({ path: info.outputPath(`sizes-full-screen-${round}.png`) });
    await viewer.getByRole('button', { name: 'Close', exact: true }).click();
  }
});

/** Width and height from a JPEG's frame header (SOFn). */
function jpegSize(b: Buffer) {
  let pos = 2;
  while (pos + 9 < b.length && b[pos] === 0xff) {
    const marker = b[pos + 1];
    if (marker >= 0xc0 && marker <= 0xcf && ![0xc4, 0xc8, 0xcc].includes(marker)) return { width: b.readUInt16BE(pos + 7), height: b.readUInt16BE(pos + 5) };
    pos += 2 + b.readUInt16BE(pos + 2);
  }
  return null;
}

test('crop before upload: only the square crop is checked and stored, without EXIF; circle and full screen show it', async ({ page }, info) => {
  test.setTimeout(180_000);
  const a = account('cropped');
  await signUp(page, a);
  // Every request body this page sends (the core's worker included).
  const bodies: { url: string; body: Buffer }[] = [];
  page.on('request', (r) => { const body = r.postDataBuffer(); if (body) bodies.push({ url: r.url(), body }); });

  // A 2400 × 1600 public photo, red | yellow | blue columns, with EXIF (camera and GPS).
  const data = await page.evaluate(() => {
    const canvas = document.createElement('canvas');
    canvas.width = 2400;
    canvas.height = 1600;
    const g = canvas.getContext('2d')!;
    [['rgb(220,40,40)', 0], ['rgb(230,200,40)', 800], ['rgb(40,80,220)', 1600]].forEach(([c, x]) => { g.fillStyle = c as string; g.fillRect(x as number, 0, 800, 1600); });
    return canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
  });
  const jpeg = Buffer.from(data, 'base64');
  const exif = Buffer.concat([Buffer.from('Exif\0\0', 'latin1'), Buffer.from('II*\0\x08\0\0\0\x01\0\x0f\x01\x02\0\x08\0\0\0\x1a\0\0\0\0\0\0\0TestCam\0', 'latin1')]);
  const original = Buffer.concat([jpeg.subarray(0, 2), Buffer.from([0xff, 0xe1, (exif.length + 2) >> 8, (exif.length + 2) & 0xff]), exif, jpeg.subarray(2)]);

  await page.getByRole('button', { name: 'Your profile', exact: true }).click();
  const details = page.getByRole('region', { name: 'Profile details' });
  await details.getByRole('button', { name: 'Change profile pictures' }).click();
  const viewer = page.getByRole('dialog', { name: 'Profile pictures' });
  await viewer.getByRole('button', { name: 'Public', exact: true }).click();
  await viewer.getByLabel('Choose a public photo').setInputFiles({ name: 'columns.jpg', mimeType: 'image/jpeg', buffer: original });
  // The square editor with the circle; zoom 200 % at the right edge (the blue column).
  const editor = viewer.getByRole('group', { name: 'Crop your public photo' });
  await expect(editor.locator('[data-overlay="circle"]')).toHaveCount(1);
  await expect(editor.locator('[data-overlay="square"]')).toHaveCount(1);
  await viewer.getByRole('slider', { name: 'Crop your public photo zoom' }).fill('200');
  await editor.focus();
  for (let i = 0; i < 6; i++) await page.keyboard.press('Shift+ArrowRight');
  await page.screenshot({ path: info.outputPath('crop-editor.png') });
  await viewer.getByRole('button', { name: 'Use this photo' }).click();
  await expect(viewer.getByRole('status')).toContainText('Saved.', { timeout: 30_000 });

  // The check saw exactly three squares of the crop (160, 800, 800: medium ≈1024 is never
  // upscaled beyond the crop; zoom 2 of the 1600 px
  // square), without EXIF; no request carried the original or anything of its size.
  const checks = bodies.filter((b) => b.url === API_URL + '/images/check');
  expect(checks).toHaveLength(1);
  const variants = (JSON.parse(checks[0].body.toString()).variants as string[]).map((v) => Buffer.from(v, 'base64'));
  expect(variants.map(jpegSize)).toEqual([{ width: 160, height: 160 }, { width: 800, height: 800 }, { width: 800, height: 800 }]);
  for (const v of variants) expect(v.includes(Buffer.from('TestCam')) || v.includes(Buffer.from('Exif\0'))).toBe(false);
  const probe = original.subarray(original.length - 4096, original.length - 2048);
  for (const { url, body } of bodies) {
    expect(body.includes(probe), `original bytes in ${url}`).toBe(false);
    expect(body.includes(Buffer.from('TestCam')), `EXIF in ${url}`).toBe(false);
  }

  // Full screen: the large size of that crop (800 px square, blue in the middle).
  const full = viewer.getByRole('img', { name: 'Your public photo' });
  await expect.poll(() => naturalWidth(full)).toBe(800);
  const centre = (image: ReturnType<Page['locator']>) => image.evaluate(async (el: HTMLImageElement) => {
    const bitmap = await createImageBitmap(await (await fetch(el.currentSrc || el.src)).blob());
    const c = new OffscreenCanvas(bitmap.width, bitmap.height);
    c.getContext('2d')!.drawImage(bitmap, 0, 0);
    return { size: [bitmap.width, bitmap.height], rgb: [...c.getContext('2d')!.getImageData(bitmap.width >> 1, bitmap.height >> 1, 1, 1).data].slice(0, 3) };
  });
  const blue = (rgb: number[]) => rgb[2] > 180 && rgb[0] < 90;
  const fullView = await centre(full);
  expect(fullView.size).toEqual([800, 800]);
  expect(blue(fullView.rgb)).toBe(true);
  // Reposition opens the same editor on the saved crop.
  await viewer.getByRole('button', { name: 'Reposition public photo' }).click();
  await expect(viewer.getByRole('button', { name: 'Save position' })).toBeVisible({ timeout: 30_000 });
  await viewer.getByRole('button', { name: 'Cancel' }).click();
  await viewer.getByRole('button', { name: 'Close', exact: true }).click();

  // The profile circle: the medium size of the same crop (≈1024, here the 800 px crop itself), also after a reload (from the server).
  for (const round of ['saved', 'reloaded']) {
    if (round === 'reloaded') {
      await page.reload();
      await opened(page);
      await page.goto('/#people');
      await page.getByRole('button', { name: 'Your profile', exact: true }).click();
    }
    const portrait = details.locator('img.portrait');
    await expect.poll(() => naturalWidth(portrait), { timeout: 30_000 }).toBe(800);
    const circle = await centre(portrait);
    expect(circle.size).toEqual([800, 800]);
    expect(blue(circle.rgb)).toBe(true);
  }
});
