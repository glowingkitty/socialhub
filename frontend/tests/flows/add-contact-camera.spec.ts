import { test, expect } from '@playwright/test';
import { healthy } from '../helpers';
import { INSTAGRAM_QR, TELEGRAM_QR, camera, fakeCameraFile, mockPlaces, stored } from '../contact-helpers';

// Fake camera alternating an Instagram and a Telegram profile QR code every second.
test.use(camera(fakeCameraFile('instagram-telegram', INSTAGRAM_QR, TELEGRAM_QR)));

test('scan to save, then scan a second platform into the same form', async ({ page }) => {
  const errors: string[] = [];
  page.on('pageerror', (error) => errors.push(error.message));
  await mockPlaces(page);
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Add contact', exact: true }).click();
  // Desktop: the scan area starts minimized; clicking it opens the camera.
  if (page.viewportSize()!.width >= 900) await page.getByRole('button', { name: 'Click to scan QR code' }).click();

  // A scan goes straight to the form with the account linked and the name focused.
  const form = page.getByRole('region', { name: 'Enter a contact' });
  const linked = form.getByRole('button', { name: /(Instagram|Telegram) linked:/ });
  await expect(linked).toHaveCount(1, { timeout: 15000 });
  const first = (await linked.getAttribute('aria-label'))!.startsWith('Instagram') ? 'Instagram' : 'Telegram';
  const second = first === 'Instagram' ? 'Telegram' : 'Instagram';
  await expect(form.getByLabel('Name', { exact: true })).toBeFocused();
  await form.getByLabel('Name', { exact: true }).fill('Robin Lee');

  // The unlinked platform reuses the scanner, named for that app.
  await form.getByRole('button', { name: `Add ${second}` }).click();
  await expect(page.getByText(`Scan the ${second} QR code`)).toBeVisible();
  await expect(page.getByRole('button', { name: 'Back to editing contact' })).toBeVisible();
  await expect(form.getByRole('button', { name: `${second} linked:`, exact: false })).toBeVisible({ timeout: 15000 });
  await expect(form.getByRole('button', { name: `${first} linked:`, exact: false })).toBeVisible();
  await expect(form.getByLabel('Name', { exact: true })).toHaveValue('Robin Lee');
  await healthy(page);
  await form.getByRole('button', { name: 'Save contact' }).click();

  const pane = page.getByRole('region', { name: 'Contact details' });
  await expect(pane.getByRole('link', { name: 'Open Instagram @robin.sketches.demo' })).toHaveAttribute('href', 'https://www.instagram.com/robin.sketches.demo/');
  await expect(pane.getByRole('link', { name: 'Open Telegram @robin_demo' })).toHaveAttribute('href', 'https://t.me/robin_demo');
  const data = await stored(page);
  expect(data.contacts[0].accounts.map((account: { raw: string }) => account.raw).sort()).toEqual([INSTAGRAM_QR, TELEGRAM_QR].sort());
  expect(data.contacts[0].accounts.every((account: { via: string }) => account.via === 'camera')).toBe(true);
  expect(errors).toEqual([]);
});
