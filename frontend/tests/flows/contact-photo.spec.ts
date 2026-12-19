import { test, expect, type Locator, type Page } from '@playwright/test';
import QRCode from 'qrcode';
import { healthy } from '../helpers';
import { mockPlaces, stored } from '../contact-helpers';

// The photo of a manually added contact ("Capture a photo of you two") shows everywhere the
// contact appears: the saved profile, the People grid card (both card styles) and the People
// map pin; after a reload (IndexedDB) and right after the photo is changed (old one removed).
// Apple counterpart: apple/SocialHubUITests/ContactPhotoUITests.swift.
const NAME = 'Robin Lee';
const ADDRESS = 'Musterstraße 12, 10115 Berlin, Germany';

const sources = (scope: Locator) => scope.locator('img').evaluateAll((images) => images.map((image) => (image as HTMLImageElement).src));
const photoIds = (page: Page) => page.evaluate(() => new Promise<string[]>((resolve, reject) => {
  // Sealed store (lib/secure-store.ts): only the photo ids are readable.
  const request = indexedDB.open('socialhub-ui-demo-photos-v2', 1);
  request.onerror = () => reject(request.error);
  request.onupgradeneeded = () => { request.result.createObjectStore('keys'); request.result.createObjectStore('items'); };
  request.onsuccess = () => {
    const keys = request.result.transaction('items').objectStore('items').getAllKeys();
    keys.onsuccess = () => { resolve(keys.result.map(String)); request.result.close(); };
  };
}));

async function expectPhotoEverywhere(page: Page, expected?: string) {
  const back = page.getByRole('region', { name: 'Contact details' }).getByRole('button', { name: 'Back to people', exact: true });
  if (await back.isVisible()) await back.click();
  const card = page.getByRole('button', { name: `View ${NAME}'s profile` }).first();
  await expect(card).toBeVisible();
  // The portrait is the stored photo, not the initials placeholder. A contact without a
  // background of its own gets the generated pattern behind it: the photo is no longer repeated
  // as the background (03f98fb0).
  const portrait = card.locator('img.portrait');
  await expect(portrait).toHaveAttribute('src', /^blob:/);
  await expect(card.locator('img.cover')).toHaveAttribute('src', /^data:image\/svg\+xml,/);
  const cardSources = await sources(card);
  expect(cardSources).toHaveLength(2);
  const shownPortrait = (await portrait.getAttribute('src'))!;
  if (expected) expect(shownPortrait).toBe(expected);

  await page.getByRole('button', { name: 'Show map' }).click();
  const map = page.getByRole('region', { name: 'Map of people' });
  // Current-city pins (6c2327f3) sit at the Berlin centre and cluster with this home pin when
  // zoomed out; this test is about the home pin, so that layer is hidden (remembered).
  const current = map.getByRole('button', { name: 'Current city', exact: true });
  if (await current.getAttribute('aria-pressed') === 'true') await current.click();
  await expect(current).toHaveAttribute('aria-pressed', 'false');
  const pin = map.getByRole('button', { name: NAME, exact: true });
  await expect(pin).toBeVisible();
  await expect.poll(async () => (await sources(pin))[0]).toMatch(/^blob:/);
  if (expected) expect(await sources(pin)).toEqual([expected]);
  // The photo really decodes (a revoked object URL would leave it at 0×0).
  await expect.poll(() => pin.locator('img').evaluate((image: HTMLImageElement) => image.complete && image.naturalWidth > 0)).toBe(true);
  await page.getByRole('button', { name: 'Hide map' }).click();
  return shownPortrait;
}

test('a contact photo shows in the profile, grid card and map pin, after reload and after a change', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  // A code-drawn JPEG so the test also works after the demo photos are removed.
  const photo = Buffer.from(await page.evaluate(async () => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 480, height: 600 });
    const context = canvas.getContext('2d')!;
    context.fillStyle = '#167B80';
    context.fillRect(0, 0, 480, 600);
    context.fillStyle = '#D27B32';
    context.beginPath();
    context.arc(240, 260, 130, 0, Math.PI * 2);
    context.fill();
    const blob = await new Promise<Blob>((resolve) => canvas.toBlob((value) => resolve(value!), 'image/jpeg', 0.9));
    return [...new Uint8Array(await blob.arrayBuffer())];
  }));
  await form.getByLabel('Take or choose a photo of you two').setInputFiles({ name: 'us.jpg', mimeType: 'image/jpeg', buffer: photo });
  await page.getByRole('button', { name: 'Use this photo' }).click();
  await expect(form.getByRole('img', { name: 'Contact photo' })).toBeVisible();
  await form.getByLabel('Name', { exact: true }).fill(NAME);
  const address = form.getByRole('group', { name: /Home address/ });
  await address.getByRole('textbox', { name: 'Home address' }).fill('Musterstr 12');
  await address.getByRole('list', { name: 'Address suggestions' }).getByRole('button', { name: ADDRESS }).click();
  await form.getByRole('button', { name: 'Save contact' }).click();

  const details = page.getByRole('region', { name: 'Contact details' });
  await expect(details.getByRole('img', { name: `Photo of ${NAME}` })).toHaveAttribute('src', /^blob:/);
  await details.getByRole('button', { name: 'Change profile pictures' }).click();
  const picture = page.getByRole('dialog', { name: 'Profile picture' });
  await expect(picture.getByRole('img', { name: 'Profile picture' })).toBeVisible();
  const viewport = page.viewportSize()!;
  const bounds = (await picture.boundingBox())!;
  expect([bounds.x, bounds.y, bounds.width, bounds.height]).toEqual([0, 0, viewport.width, viewport.height]);
  await picture.getByRole('button', { name: 'Close', exact: true }).click();
  await expect(picture).toHaveCount(0);
  const first = (await stored(page)).contacts[0].photoId as string;
  expect(await photoIds(page)).toEqual([first]);
  const shown = await expectPhotoEverywhere(page);
  await healthy(page);

  // Cold start: the photo comes back from IndexedDB in the grid and on the map.
  await page.evaluate(() => (globalThis as any).__shFlush());
  await page.reload();
  await expectPhotoEverywhere(page);

  // Change the photo: the new one shows at once everywhere and the old one is deleted.
  await page.getByRole('button', { name: `View ${NAME}'s profile` }).first().click();
  await page.getByRole('region', { name: 'Contact details' }).getByRole('button', { name: 'Edit contact' }).click();
  const edit = page.getByRole('region', { name: 'Edit contact' });
  await page.evaluate(() => {
    const decode = window.createImageBitmap;
    const ready = new Promise<void>((resolve) => {
      window.addEventListener('release-contact-photo-decode', () => resolve(), { once: true });
    });
    window.createImageBitmap = async (image) => {
      await ready;
      window.createImageBitmap = decode;
      return window.createImageBitmap(image);
    };
  });
  await edit.getByLabel('Take or choose a photo of you two').setInputFiles({ name: 'new.png', mimeType: 'image/png', buffer: await QRCode.toBuffer('a new photo of us', { width: 300 }) });
  const save = edit.getByRole('button', { name: 'Save contact' });
  await expect(save).toBeDisabled();
  await page.evaluate(() => window.dispatchEvent(new Event('release-contact-photo-decode')));
  await page.getByRole('button', { name: 'Use this photo' }).click();
  await save.click();
  const portrait = page.getByRole('region', { name: 'Contact details' }).getByRole('img', { name: `Photo of ${NAME}` });
  await expect(portrait).toHaveAttribute('src', /^blob:/);
  const changed = (await portrait.getAttribute('src'))!;
  expect(changed).not.toBe(shown);
  const second = (await stored(page)).contacts[0].photoId as string;
  expect(second).not.toBe(first);
  await expect.poll(() => photoIds(page)).toEqual([second]);
  await expectPhotoEverywhere(page, changed);
  await healthy(page);
});

test('portrait-reveal and background card styles both show the contact photo', async ({ page }) => {
  await page.goto('/#add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await form.getByLabel('Take or choose a photo of you two').setInputFiles({ name: 'us.png', mimeType: 'image/png', buffer: await QRCode.toBuffer('photo of us', { width: 300 }) });
  const crop = page.getByRole('dialog', { name: 'Crop photo' });
  await crop.getByRole('button', { name: 'Use this photo' }).click();
  await expect(crop).toHaveCount(0);
  await expect(form.getByRole('img', { name: 'Contact photo', exact: true })).toBeVisible();
  const name = form.getByLabel('Name', { exact: true });
  await name.fill(NAME);
  await expect(name).toHaveValue(NAME);
  await form.getByRole('button', { name: 'Save contact' }).click();
  const details = page.getByRole('region', { name: 'Contact details' });
  await expect(details.getByRole('img', { name: `Photo of ${NAME}` })).toHaveAttribute('src', /^blob:/);
  await page.goto('/#people');
  await expect(details).toHaveCount(0);
  const card = page.getByRole('button', { name: `View ${NAME}'s profile` }).first();
  for (const style of ['portrait', 'background']) {
    await page.evaluate((value) => {
      const key = 'socialhub-demo-settings-v1';
      const settings = JSON.parse(localStorage.getItem(key) || '{}');
      localStorage.setItem(key, JSON.stringify({ ...settings, profileCards: value }));
      return (globalThis as any).__shFlush();
    }, style);
    await page.reload();
    await expect(card).toBeVisible();
    // Both styles show the photo as the portrait over the generated background (03f98fb0; a
    // generated background has no monochrome copy); only the portrait style reveals on hover.
    await expect(card.locator('img.portrait')).toHaveAttribute('src', /^blob:/);
    await expect(card.locator('img.cover')).toHaveAttribute('src', /^data:image\/svg\+xml,/);
    expect(await sources(card)).toHaveLength(2);
    if (style === 'portrait') await expect(card).toHaveClass(/\bportrait-reveal\b/);
    else await expect(card).not.toHaveClass(/\bportrait-reveal\b/);
  }
});

test('the initials avatar opens the file chooser and saves only the crop', async ({ page }) => {
  await page.goto('/#add_contact');
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const form = page.getByRole('region', { name: 'Enter a contact' });
  await form.getByLabel('Name', { exact: true }).fill(NAME);
  await form.getByRole('button', { name: 'Save contact' }).click();
  const details = page.getByRole('region', { name: 'Contact details' });
  await expect(details.getByRole('heading', { name: NAME })).toBeVisible();
  const chooser = page.waitForEvent('filechooser');
  await details.getByRole('button', { name: 'Change profile pictures' }).click();
  await (await chooser).setFiles({ name: 'portrait.png', mimeType: 'image/png', buffer: await QRCode.toBuffer('portrait', { width: 300 }) });
  const crop = page.getByRole('dialog', { name: 'Crop photo' });
  await expect(crop.getByRole('slider', { name: 'Crop contact photo zoom' })).toBeVisible();
  await crop.getByRole('slider', { name: 'Crop contact photo zoom' }).fill('200');
  await crop.getByRole('button', { name: 'Use this photo' }).click();
  const photo = details.getByRole('img', { name: `Photo of ${NAME}` });
  await expect(photo).toHaveAttribute('src', /^blob:/);
  await expect.poll(() => photo.evaluate((image: HTMLImageElement) => [image.naturalWidth, image.naturalHeight])).toEqual([150, 150]);
});
