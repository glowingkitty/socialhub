// After sign-up the header stays as designed (••• left, share and profile right): no username on
// screen (owner request 28 Nov 2026). The account sheet (sync, passkeys, devices, log out) opens
// from Settings → Account and profile, or Privacy and security.
import { test, expect } from '@playwright/test';
import { account, openAccount, signUp } from './backend';
import { openSettings } from '../settings';

test('no username at the top after sign-up; the account sheet opens from Settings', async ({ page }) => {
  const a = account('nopill');
  await signUp(page, a);
  await page.goto('/#people');
  await expect(page.locator('html')).toHaveAttribute('data-signed-in', a.username, { timeout: 30000 });
  // Nothing on screen outside a dialog shows the username.
  await expect(page.locator('body > :not([role=dialog])').getByText(a.username, { exact: false })).toHaveCount(0);
  await expect(page.locator('.ag-account-pill')).toHaveCount(0);
  const header = page.locator('.app-header');
  await expect(header.getByRole('button', { name: /^Open (settings|menu)$/ }).first()).toBeVisible();
  await expect(header.getByRole('button', { name: 'Share your profile' })).toBeVisible();
  await expect(header.getByRole('button', { name: /^Your profile/ })).toBeVisible();

  const sheet = await openAccount(page);
  await expect(sheet.getByText(a.username, { exact: false })).toBeVisible();
  await expect(sheet.getByRole('button', { name: 'Sign out' })).toBeVisible();
  await sheet.getByRole('button', { name: 'Close', exact: true }).click();
  const menu = await openSettings(page, 'Privacy and security');
  await menu.getByRole('button', { name: /^Passkeys(, authenticator)? and devices$/ }).click();
  await expect(page.getByRole('dialog', { name: 'Account' }).getByRole('button', { name: 'Add a passkey' })).toBeVisible();
});
