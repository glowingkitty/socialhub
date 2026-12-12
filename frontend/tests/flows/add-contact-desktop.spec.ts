import { test, expect, type Page } from '../motion';

/** Count camera requests (no real camera in tests). */
async function stubCamera(page: Page) {
  await page.addInitScript(() => {
    const calls = { count: 0 };
    (window as unknown as { __camera: typeof calls }).__camera = calls;
    const fake = async () => {
      calls.count++;
      throw new DOMException('No camera in tests', 'NotFoundError');
    };
    if (navigator.mediaDevices) navigator.mediaDevices.getUserMedia = fake;
    else Object.defineProperty(navigator, 'mediaDevices', { configurable: true, value: { getUserMedia: fake } });
  });
}
const cameraCalls = (page: Page) => page.evaluate(() => (window as unknown as { __camera: { count: number } }).__camera.count);

test('People plus opens a blurred bottom sheet and Escape restores People', async ({ page }) => {
  await stubCamera(page);
  await page.goto('/#people');
  const fab = page.getByRole('button', { name: 'Add contact', exact: true });
  await fab.click();
  const sheet = page.getByRole('dialog', { name: 'Add contact', exact: true });
  await expect(sheet.getByRole('heading', { name: 'Tap via NFC or scan QR code' })).toBeVisible();
  await expect(sheet.getByRole('link', { name: 'Import instead' })).toBeVisible();
  await expect(page.getByRole('menu')).toHaveCount(0);
  await expect(page.getByRole('navigation', { name: 'Main navigation' })).toHaveCount(0);
  await expect.poll(() => sheet.evaluate((element) => getComputedStyle(element, '::backdrop').backdropFilter)).toContain('blur(');
  await expect.poll(() => sheet.evaluate((element) => Math.abs(innerHeight - element.getBoundingClientRect().bottom))).toBeLessThan(1);
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);
  await expect(fab).toBeFocused();
});

test('one navigation control: a back button labelled with its destination, no Close', async ({ page }) => {
  await stubCamera(page);
  await page.goto('/add_contact');
  const back = page.getByRole('button', { name: 'Back to people' });
  await expect(back).toHaveText('People');
  expect(await back.evaluate((element) => Math.min((element as HTMLElement).offsetWidth, (element as HTMLElement).offsetHeight))).toBeGreaterThanOrEqual(44);
  await expect(page.getByRole('link', { name: 'Close add contact' })).toHaveCount(0);
  // The form: back to the scanner, still no Close.
  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  await expect(page.getByRole('button', { name: 'Back to scanner' })).toHaveText('Scan');
  await expect(page.getByRole('button', { name: /^Close/ })).toHaveCount(0);
});

test('the plus opens the scanner directly, on laptops too', async ({ page }) => {
  await stubCamera(page);
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Add contact', exact: true }).click();

  await expect(page.getByRole('button', { name: 'Click to scan QR code' })).toHaveCount(0);
  await expect.poll(() => cameraCalls(page)).toBe(1);
  // Scanning from a photo and showing your own QR are not part of this flow (Share has your QR).
  await expect(page.getByLabel('Scan QR from a photo')).toHaveCount(0);
  await expect(page.getByRole('link', { name: 'Show my QR' })).toHaveCount(0);
});

test.describe('touch screens', () => {
  test.use({ hasTouch: true, isMobile: true });
  test('the camera starts automatically', async ({ page }) => {
    await stubCamera(page);
    await page.goto('/add_contact');
    await expect.poll(() => cameraCalls(page)).toBe(1);
    await expect(page.getByRole('button', { name: 'Click to scan QR code' })).toHaveCount(0);
  });
});
