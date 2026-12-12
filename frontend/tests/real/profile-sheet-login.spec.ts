import { expect, test } from '@playwright/test';
import { readdirSync } from 'node:fs';
import { MAILBOX, account, mailCode, opened, signUp, signedIn } from './backend';

test('the signed-out profile sheet opens login and returns to the profile draft @phone', async ({ page }, info) => {
  await page.goto('/#people');
  await opened(page);
  await page.locator('.header-right .my-profile').click();

  const profile = page.getByRole('dialog', { name: 'Your profile' });
  const name = profile.getByRole('textbox', { name: 'Your name' });
  const login = profile.getByRole('button', { name: 'Log in', exact: true });
  const next = profile.getByRole('button', { name: 'Continue', exact: true });
  await expect(next).toHaveClass(/primary/);
  await expect(login).toBeVisible();
  expect(await profile.evaluate((dialog) => getComputedStyle(dialog, '::backdrop').backdropFilter)).toContain('blur(');
  await page.screenshot({ path: info.outputPath('guest-consent-sheet.png') });
  await name.fill('Mika');
  await login.click();

  const accountDialog = page.getByRole('dialog', { name: 'SocialHub account' });
  const form = accountDialog.getByRole('form', { name: 'Log in' });
  await expect(accountDialog.getByRole('tab', { name: 'Log in' })).toHaveAttribute('aria-selected', 'true');
  await expect(form.getByRole('button', { name: 'Log in with a passkey' })).toBeVisible();
  await expect(form.getByLabel('Password')).toBeVisible();
  expect(await accountDialog.evaluate((dialog) => getComputedStyle(dialog, '::backdrop').backdropFilter)).toContain('blur(');
  await page.screenshot({ path: info.outputPath('guest-profile-login.png') });
  await accountDialog.getByRole('button', { name: 'Back', exact: true }).click();
  await expect(accountDialog).toHaveCount(0);
  await expect(name).toHaveValue('Mika');
  await expect(login).toBeFocused();
  await expect(profile.getByRole('checkbox')).not.toBeChecked();
  await profile.getByRole('checkbox').check();
  await next.click();
  await expect(profile).toHaveCount(0);
  await expect(page.getByRole('heading', { name: 'Mika', exact: true })).toBeVisible();
});

test('logging in from the profile sheet finishes without creating a guest profile', async ({ page, browser }) => {
  const user = account('profilelogin');
  const existing = await browser.newPage();
  await signUp(existing, user);
  await existing.close();

  await page.goto('/#people');
  await opened(page);
  await page.locator('.header-right .my-profile').click();
  await page.getByRole('dialog', { name: 'Your profile' }).getByRole('button', { name: 'Log in', exact: true }).click();

  const form = page.getByRole('form', { name: 'Log in' });
  await form.getByLabel('Email').fill(user.email);
  await form.getByLabel('Password').fill(user.password);
  // Signup and login can write mail within the same filesystem timestamp.
  const previousMessages = new Set(readdirSync(MAILBOX));
  await form.getByRole('button', { name: 'Log in with password' }).click();
  await form.getByLabel('Code from the email').fill(await mailCode(user.email, 0, previousMessages));
  await form.getByRole('button', { name: 'Log in', exact: true }).click();
  await signedIn(page, user);
  await expect(page.locator('.local-profile-sheet')).toHaveCount(0);
  await expect(page.getByRole('dialog', { name: 'SocialHub account' })).toHaveCount(0);
});
