// Settings → Security against the real server (docs/specs/account-security.md): two browsers of
// one account see each other in the device list; signing one out ends its access and clears it;
// a password change and a new recovery key right after sign-up need no extra confirmation.
import { test, expect } from '@playwright/test';
import { openSettings } from '../settings';
import { account, enrollAuthenticator, logIn, mailCode, openGuestLogin, opened, signUp, signedInMarker } from './backend';

test('the device list, signing out another browser, and credential changes', async ({ browser }) => {
  test.setTimeout(240_000);
  const a = account('secdev');
  const one = await (await browser.newContext()).newPage();
  const two = await (await browser.newContext()).newPage();
  await signUp(one, a);
  await logIn(two, a, await enrollAuthenticator(one));

  let menu = await openSettings(one, 'Security');
  // Signed-in devices: a row with the count; the list opens in a sheet.
  await menu.getByTestId('security-devices-row').click();
  const devices = one.getByRole('dialog', { name: 'Signed-in devices' }).getByRole('list', { name: 'Signed-in devices' });
  await expect(devices.getByRole('listitem')).toHaveCount(2);
  await expect(devices.getByText('This device', { exact: true })).toHaveCount(1);
  await expect(devices.getByText(/^Browser/).first()).toBeVisible();
  await expect(devices.getByText(/Signed in today · Active today/).first()).toBeVisible();

  // Sign the second browser out.
  const other = devices.getByRole('listitem').filter({ hasNot: one.getByText('This device', { exact: true }) });
  await other.getByRole('button', { name: /^Sign out / }).click();
  const confirm = one.getByRole('dialog', { name: /^Sign out .*\?$/ }).getByRole('button', { name: 'Sign out' });
  const cleared = two.getByText('This device was signed out from another device. It has been cleared.');
  // Observe the notice before revoking the session. Focusing the browser starts a sync
  // without navigating away from a sign-out redirect that may already be in progress.
  await Promise.all([
    expect(cleared).toBeVisible({ timeout: 30_000 }),
    (async () => {
      await confirm.click();
      await expect(devices.getByRole('listitem')).toHaveCount(1);
      await two.bringToFront();
    })(),
  ]);
  await expect(signedInMarker(two)).toHaveCount(0);
  await one.keyboard.press('Escape');

  // Right after sign-up this browser counts as recently confirmed.
  menu = await openSettings(one, 'Security');
  await menu.getByRole('button', { name: 'Change password' }).click();
  const password = one.getByRole('dialog', { name: 'Change password' });
  await password.getByLabel('New password', { exact: true }).fill('Password123!');
  await password.getByLabel('Confirm password', { exact: true }).fill('Password123!');
  await expect(password.getByRole('status')).toContainText('This password is too common');
  await password.getByRole('button', { name: 'Change password' }).click();
  await expect(password.getByRole('alert')).toContainText('This password is too common');
  await password.getByLabel('New password', { exact: true }).fill('a much longer password 2026');
  await password.getByLabel('Confirm password', { exact: true }).fill('a much longer password 2026');
  await password.getByRole('button', { name: 'Change password' }).click();
  await expect(one.locator('.toast').filter({ hasText: 'Password changed.' })).toBeVisible();
  await menu.getByTestId('security-recovery').click();
  const recoverySheet = one.getByRole('dialog', { name: 'Recovery key', exact: true });
  await recoverySheet.getByRole('button', { name: 'Create a recovery key' }).click();
  const key = one.getByRole('dialog', { name: 'Your new recovery key' });
  const text = (await key.getByLabel('Recovery key').textContent())!;
  expect(text).toMatch(/^([0-9A-Z]{4}-){12}[0-9A-Z]{4}$/);
  // Done only after typing the last 4 characters (docs/specs/login.md).
  await expect(key.getByRole('button', { name: 'Done' })).toBeDisabled();
  await key.getByLabel('Type the last 4 characters of the key').fill(text.slice(-4).toLowerCase());
  await key.getByRole('button', { name: 'Done' }).click();
  await expect(recoverySheet.getByText('You have a recovery key.')).toBeVisible();

  // The recovery form applies the same checks before consuming the recovery key.
  const recovery = await browser.newPage();
  try {
    await recovery.goto('/#people');
    await opened(recovery);
    await openGuestLogin(recovery);
    await recovery.getByRole('button', { name: 'Forgot your password?' }).click();
    const form = recovery.getByRole('form', { name: 'Recover your account' });
    await form.getByLabel('Email').fill(a.email);
    const requested = Date.now();
    await form.getByRole('button', { name: 'Send code' }).click();
    await form.getByLabel('Code from the email').fill(await mailCode(a.email, requested));
    await form.getByLabel('Recovery key or backup code', { exact: true }).fill(text);
    await form.getByLabel('New password', { exact: true }).fill('Password123!');
    await form.getByLabel('Confirm password', { exact: true }).fill('Correct the mismatch');
    await form.getByRole('button', { name: 'Recover account' }).click();
    await expect(form.getByRole('alert')).toContainText('The passwords don’t match.');
    await form.getByLabel('Confirm password', { exact: true }).fill('Password123!');
    await form.getByRole('button', { name: 'Recover account' }).click();
    await expect(form.getByRole('alert')).toContainText('This password is too common');
    await form.getByLabel('New password', { exact: true }).fill('Morning ferries cross in pairs');
    await form.getByLabel('Confirm password', { exact: true }).fill('Morning ferries cross in pairs');
    await form.getByRole('button', { name: 'Recover account' }).click();
    await expect(recovery.getByText('You’re back in. Your old recovery key no longer works. Save the new one now.')).toBeVisible();
    const newKey = (await recovery.getByLabel('Recovery key', { exact: true }).textContent())!;
    expect(newKey).not.toBe(text);
    await recovery.getByLabel('Type the last 4 characters of the key').fill(newKey.slice(-4));
    await recovery.getByRole('button', { name: 'Done', exact: true }).click();
    await expect(signedInMarker(recovery)).toHaveCount(1);
  } finally { await recovery.close(); }
});

test('app lock with the core PIN check', async ({ page }) => {
  const a = account('seclock');
  await signUp(page, a);
  const menu = await openSettings(page, 'Security');
  await menu.getByRole('switch', { name: 'Lock SocialHub' }).check();
  const form = page.getByRole('form', { name: 'Choose a PIN' });
  await form.getByLabel('PIN', { exact: true }).fill('13572468');
  await form.getByLabel('Repeat PIN').fill('13572468');
  await form.getByRole('button', { name: 'Turn on' }).click();
  await expect(form).toHaveCount(0);
  await page.reload();
  const lock = page.getByRole('dialog', { name: 'SocialHub is locked' });
  await expect(lock).toBeVisible();
  await lock.getByLabel('PIN').fill('13572460');
  await lock.getByRole('button', { name: 'Unlock' }).click();
  await expect(lock.getByRole('alert')).toHaveText('Wrong PIN. Try again.');
  await lock.getByLabel('PIN').fill('13572468');
  await lock.getByRole('button', { name: 'Unlock' }).click();
  await expect(lock).toHaveCount(0);
  await expect(signedInMarker(page)).toHaveCount(1);
});
