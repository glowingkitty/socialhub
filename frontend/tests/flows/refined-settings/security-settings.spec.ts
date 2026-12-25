// Settings → Security in the fixture demo (docs/specs/account-security.md): the device list with
// sign-out, "Confirm it's you" before a credential change, the recovery key shown once, and the
// optional app lock with a PIN. Native: SecuritySettingsUITests, SecurityTests.
import { expect, test } from '../../refined';
import { openSettings } from '../../refined-settings';

test('devices, sign-out, re-authentication and a new recovery key', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page, 'Security');
  // Security alerts can't be turned off: said under the Devices section's "Learn more".
  await menu.getByRole('region', { name: 'Devices' }).getByTestId('settings-more').click();
  await expect(page.getByRole('dialog', { name: 'Devices' })).toContainText('These alerts can’t be turned off.');
  await page.keyboard.press('Escape');
  // Signed-in devices: a row with the count; the list opens in a sheet.
  await expect(menu.getByTestId('security-devices-row')).toContainText('2');
  await menu.getByTestId('security-devices-row').click();
  const sheet = page.getByRole('dialog', { name: 'Signed-in devices' });
  const devices = sheet.getByRole('list', { name: 'Signed-in devices' });
  await expect(devices.getByRole('listitem')).toHaveCount(2);
  await expect(devices.getByText('This device', { exact: true })).toHaveCount(1);
  await expect(devices.getByText(/Signed in .* · Active today/).first()).toBeVisible();

  // Sign out the iPhone, after a confirmation that says what it does.
  await sheet.getByRole('button', { name: 'Sign out iPhone' }).click();
  const confirm = page.getByRole('dialog', { name: 'Sign out iPhone?' });
  await expect(confirm.getByText('loses access at once', { exact: false })).toBeVisible();
  await confirm.getByRole('button', { name: 'Sign out' }).click();
  await expect(devices.getByRole('listitem')).toHaveCount(1);
  await expect(sheet.getByRole('button', { name: 'Sign out of all other devices' })).toHaveCount(0);
  await expect(page.locator('.toast').filter({ hasText: 'Signed out.' })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);

  // A new password: too short first, then "Confirm it's you" with an emailed code.
  await menu.getByRole('button', { name: 'Change password' }).click();
  const password = page.getByRole('dialog', { name: 'Change password' });
  await password.getByLabel('New password', { exact: true }).fill('short');
  await password.getByLabel('Confirm password').fill('short');
  await password.getByRole('button', { name: 'Change password' }).click();
  await expect(password.getByRole('alert')).toHaveText('Use at least 12 characters.');
  await password.getByLabel('New password', { exact: true }).fill('a much longer password 2026');
  await password.getByLabel('Confirm password').fill('a much longer password 2026');
  await password.getByRole('button', { name: 'Change password' }).click();
  const reauth = page.getByRole('dialog', { name: 'Confirm it’s you' });
  await expect(reauth).toBeVisible();
  await reauth.getByRole('button', { name: /Send a code to/ }).click();
  await reauth.getByLabel('Code from the email').fill('123456');
  await reauth.getByRole('button', { name: 'Confirm' }).click();
  await expect(reauth).toHaveCount(0);
  await expect(page.locator('.toast').filter({ hasText: 'Password changed.' })).toBeVisible();

  // Within the next minutes no second confirmation: the key is shown once.
  await menu.getByTestId('security-recovery').click();
  const recovery = page.getByRole('dialog', { name: 'Recovery key', exact: true });
  await recovery.getByRole('button', { name: 'Create a recovery key' }).click();
  const key = page.getByRole('dialog', { name: 'Your new recovery key' });
  const text = (await key.getByLabel('Recovery key').textContent())!;
  expect(text).toMatch(/^([0-9A-Z]{4}-){12}[0-9A-Z]{4}$/);
  await expect(key.getByRole('button', { name: 'Download PDF' })).toBeVisible();
  await expect(key.getByRole('button', { name: 'Copy' })).toBeVisible();
  await expect(key.getByRole('button', { name: 'Done' })).toBeDisabled();
  await key.getByLabel('Type the last 4 characters of the key').fill('XXXX' === text.slice(-4) ? 'YYYY' : 'XXXX');
  await expect(key.getByRole('button', { name: 'Done' })).toBeDisabled();
  await key.getByLabel('Type the last 4 characters of the key').fill(text.slice(-4).toLowerCase());
  await key.getByRole('button', { name: 'Done' }).click();
  await expect(recovery.getByText('You have a recovery key.')).toBeVisible();
  await expect(menu.getByText('Your account is protected.')).toBeVisible();
  await expect(recovery.getByRole('button', { name: 'Replace recovery key' })).toBeVisible();
  await recovery.getByRole('button', { name: 'Remove recovery key' }).click();
  await expect(page.locator('.toast').filter({ hasText: 'Recovery key removed.' })).toBeVisible();
});

test('account protection: authenticator app instead of the email code, then password only after the warning', async ({ page }) => {
  await page.goto('/#people');
  const menu = await openSettings(page, 'Security');
  // Login on a new device: a row with the current step that opens the three choices.
  const factor = menu.getByTestId('second-factor');
  // The choices sheet: a row per step (the hidden radio is checked by tapping its row).
  const choices = page.getByRole('radiogroup', { name: 'Login on a new device' });
  await expect(factor).toContainText('Email code');
  await factor.click();
  await expect(choices.getByRole('radio', { name: /^Email code/ })).toBeChecked();

  await choices.getByText('Authenticator app', { exact: true }).click();
  await expect(choices).toHaveCount(0);
  const setup = page.getByRole('dialog', { name: 'Set up an authenticator app' });
  await expect(setup.getByRole('img', { name: 'Authenticator setup QR code' })).toBeVisible();
  await expect(setup.getByLabel('Setup key', { exact: true })).toHaveText(/^[A-Z2-7 ]+$/);
  await setup.getByLabel('Code from the app').fill('123456');
  await setup.getByRole('button', { name: 'Turn on' }).click();
  await expect(setup).toHaveCount(0);
  await expect(factor).toContainText('Authenticator app');

  await factor.click();
  await choices.getByText('Password only', { exact: true }).click();
  const off = page.getByRole('dialog', { name: 'Turn off the second step?' });
  await expect(off.getByRole('alert')).toHaveText('Anyone with your password can log in to your account and read your messages. Not recommended.');
  await off.getByLabel('Your password').fill('the account password 2026');
  await off.getByRole('button', { name: 'Turn off' }).click();
  // A fresh confirmation first.
  const reauth = page.getByRole('dialog', { name: 'Confirm it’s you' });
  await reauth.getByRole('button', { name: /Send a code to/ }).click();
  await reauth.getByLabel('Code from the email').fill('123456');
  await reauth.getByRole('button', { name: 'Confirm' }).click();
  await expect(factor).toContainText('Password only');
  await expect(menu.getByText('Anyone with your password can log in. Turn on a second step.')).toBeVisible();
  // Back on in one choice.
  await factor.click();
  await choices.getByText('Email code', { exact: true }).click();
  await expect(factor).toContainText('Email code');
});

test('app lock: off by default, a PIN to turn it on, locked after a reload', async ({ page }) => {
  await page.goto('/#people');
  let menu = await openSettings(page, 'Security');
  const toggle = menu.getByRole('switch', { name: 'Lock SocialHub' });
  await expect(toggle).not.toBeChecked();
  await expect(menu.getByTestId('app-lock-after')).toBeDisabled();
  await menu.getByRole('region', { name: 'App lock' }).getByTestId('settings-more').click();
  await expect(page.getByRole('dialog', { name: 'App lock' })).toContainText('It adds no encryption');
  await page.keyboard.press('Escape');

  await toggle.check();
  // The PIN is chosen in a sheet, with "Lock after" as choice rows.
  const form = page.getByRole('form', { name: 'Choose a PIN' });
  await form.getByLabel('PIN', { exact: true }).fill('2468');
  await form.getByRole('button', { name: 'Turn on' }).click();
  await expect(form.getByRole('alert')).toHaveText('Choose a PIN of 6 to 12 digits.');
  await form.getByLabel('PIN', { exact: true }).fill('246810');
  await form.getByLabel('Repeat PIN').fill('246810');
  await form.getByRole('radiogroup', { name: 'Lock after' }).getByText('Immediately', { exact: true }).click();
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
