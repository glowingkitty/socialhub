// Settings → Security in the fixture demo (docs/specs/account-security.md): the device list with
// sign-out, "Confirm it's you" before a credential change, the recovery key shown once, and the
// optional app lock with a PIN. Native: SecuritySettingsUITests, SecurityTests.
import { test, expect } from '@playwright/test';
import { openSettings } from '../settings';

test('devices, sign-out, re-authentication and a new recovery key', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page, 'Security');
  const devices = menu.getByRole('list', { name: 'Signed-in devices' });
  await expect(devices.getByRole('listitem')).toHaveCount(2);
  await expect(devices.getByText('This device', { exact: true }).first()).toBeVisible();
  await expect(devices.getByText(/Signed in .* · Active today/).first()).toBeVisible();
  await expect(menu.getByText('These alerts can’t be turned off.', { exact: false })).toBeVisible();

  // Sign out the iPhone, after a confirmation that says what it does.
  await menu.getByRole('button', { name: 'Sign out iPhone' }).click();
  const confirm = page.getByRole('dialog', { name: 'Sign out iPhone?' });
  await expect(confirm.getByText('loses access at once', { exact: false })).toBeVisible();
  await confirm.getByRole('button', { name: 'Sign out' }).click();
  await expect(devices.getByRole('listitem')).toHaveCount(1);
  await expect(menu.getByRole('button', { name: 'Sign out of all other devices' })).toHaveCount(0);
  await expect(page.locator('.toast').filter({ hasText: 'Signed out.' })).toBeVisible();

  // A new password: too short first, then "Confirm it's you" with an emailed code.
  await menu.getByRole('button', { name: 'Change password' }).click();
  const password = page.getByRole('dialog', { name: 'Change password' });
  await password.getByLabel('New password', { exact: true }).fill('short');
  await password.getByRole('button', { name: 'Change password' }).click();
  await expect(password.getByRole('alert')).toHaveText('Choose a password with at least 12 characters.');
  await password.getByLabel('New password', { exact: true }).fill('a much longer password 2026');
  await password.getByLabel('Repeat new password').fill('a much longer password 2026');
  await password.getByRole('button', { name: 'Change password' }).click();
  const reauth = page.getByRole('dialog', { name: 'Confirm it’s you' });
  await expect(reauth).toBeVisible();
  await reauth.getByRole('button', { name: /Send a code to/ }).click();
  await reauth.getByLabel('Code from the email').fill('123456');
  await reauth.getByRole('button', { name: 'Confirm' }).click();
  await expect(reauth).toHaveCount(0);
  await expect(page.locator('.toast').filter({ hasText: 'Password changed.' })).toBeVisible();

  // Within the next minutes no second confirmation: the key is shown once.
  await menu.getByRole('button', { name: 'Create a recovery key' }).click();
  const key = page.getByRole('dialog', { name: 'Your new recovery key' });
  await expect(key.getByLabel('Recovery key')).toHaveText(/^([0-9A-Z]{4}-){12}[0-9A-Z]{4}$/);
  await key.getByRole('button', { name: 'Done' }).click();
  await expect(menu.getByText('You have a recovery key.')).toBeVisible();
  await expect(menu.getByRole('button', { name: 'Replace recovery key' })).toBeVisible();
  await menu.getByRole('button', { name: 'Remove recovery key' }).click();
  await expect(page.locator('.toast').filter({ hasText: 'Recovery key removed.' })).toBeVisible();
});

test('app lock: off by default, a PIN to turn it on, locked after a reload', async ({ page }) => {
  await page.goto('/#people');
  let menu = await openSettings(page, 'Security');
  const toggle = menu.getByRole('switch', { name: 'Lock SocialHub' });
  await expect(toggle).not.toBeChecked();
  await expect(menu.getByRole('combobox', { name: 'Lock after' })).toBeDisabled();
  await expect(menu.getByText('It adds no encryption', { exact: false })).toBeVisible();

  await toggle.check();
  const form = menu.getByRole('form', { name: 'Choose a PIN' });
  await form.getByLabel('PIN', { exact: true }).fill('2468');
  await form.getByRole('button', { name: 'Turn on' }).click();
  await expect(form.getByRole('alert')).toHaveText('Choose a PIN of 6 to 12 digits.');
  await form.getByLabel('PIN', { exact: true }).fill('246810');
  await form.getByLabel('Repeat PIN').fill('246810');
  await menu.getByRole('combobox', { name: 'Lock after' }).selectOption({ label: 'Immediately' });
  await form.getByRole('button', { name: 'Turn on' }).click();
  await expect(form).toHaveCount(0);
  await expect(toggle).toBeChecked();
  const stored = await page.evaluate(() => JSON.parse(localStorage.getItem('socialhub-app-lock') ?? 'null'));
  expect(stored).toMatchObject({ enabled: true, afterSeconds: 0 });
  expect(JSON.stringify(stored)).not.toContain('246810');

  // Locked on the next load; nothing of the app is reachable until the PIN is right.
  await page.reload();
  const lock = page.getByRole('dialog', { name: 'SocialHub is locked' });
  await expect(lock).toBeVisible();
  await lock.getByLabel('PIN').fill('111111');
  await lock.getByRole('button', { name: 'Unlock' }).click();
  await expect(lock.getByRole('alert')).toHaveText('Wrong PIN. Try again.');
  await lock.getByLabel('PIN').fill('246810');
  await lock.getByRole('button', { name: 'Unlock' }).click();
  await expect(lock).toHaveCount(0);

  // Leaving the page locks it again with "Immediately".
  await page.evaluate(() => {
    Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => 'hidden' });
    document.dispatchEvent(new Event('visibilitychange'));
    Object.defineProperty(document, 'visibilityState', { configurable: true, get: () => 'visible' });
    document.dispatchEvent(new Event('visibilitychange'));
  });
  await expect(lock).toBeVisible();
  await lock.getByLabel('PIN').fill('246810');
  await lock.getByRole('button', { name: 'Unlock' }).click();

  // Turning it off forgets the PIN.
  menu = await openSettings(page, 'Security');
  await menu.getByRole('switch', { name: 'Lock SocialHub' }).uncheck();
  expect(await page.evaluate(() => JSON.parse(localStorage.getItem('socialhub-app-lock') ?? 'null'))).toMatchObject({ enabled: false });
  expect(await page.evaluate(() => localStorage.getItem('socialhub-app-lock'))).not.toContain('hash');
  await page.reload();
  await expect(page.getByRole('dialog', { name: 'SocialHub is locked' })).toHaveCount(0);
});

test('a security alert opens Settings → Security', async ({ page }) => {
  await page.goto('/?settings=security#people');
  await expect(page.getByRole('dialog', { name: 'Settings' }).getByRole('group', { name: 'Security', exact: true })).toBeVisible();
  expect(new URL(page.url()).searchParams.get('settings')).toBeNull();
});
