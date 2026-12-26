import { expect, test, type Locator, type Page } from '@playwright/test';
import { readdirSync } from 'node:fs';
import { MAILBOX, account, mailCode, opened, signUp, signedIn } from './backend';
import { isRefined } from '../post-composer';

/** The page behind a sheet steps back: blurred, or darkened in the refined design. */
async function veiled(page: Page, dialog: Locator) {
  const style = await dialog.evaluate((element) => { const { backdropFilter, backgroundColor } = getComputedStyle(element, '::backdrop'); return { backdropFilter, backgroundColor }; });
  if (await isRefined(page)) expect(style.backgroundColor).not.toMatch(/^(transparent|rgba\(0, 0, 0, 0\))$/);
  else expect(style.backdropFilter).toContain('blur(');
}

test('the signed-out profile sheet opens login and returns to the profile draft @phone', async ({ page }, info) => {
  // On the start page someone new sees "Log in" there; the other sections have the profile button.
  await page.goto('/#posts');
  await opened(page);
  await page.locator('.header-right .my-profile').click();

  const profile = page.getByRole('dialog', { name: 'Your profile' });
  const name = profile.getByRole('textbox', { name: 'Your name' });
  const login = profile.getByRole('button', { name: 'Log in', exact: true });
  const next = profile.getByRole('button', { name: 'Continue', exact: true });
  await expect(next).toHaveClass(/primary/);
  await expect(login).toBeVisible();
  await veiled(page, profile);
  await page.screenshot({ path: info.outputPath('guest-consent-sheet.png') });
  await name.fill('Mika');
  await login.click();

  const accountDialog = page.getByRole('dialog', { name: 'SocialHub account' });
  const form = accountDialog.getByRole('form', { name: 'Log in' });
  await expect(accountDialog.getByRole('tab', { name: 'Log in' })).toHaveAttribute('aria-selected', 'true');
  await expect(form.getByRole('button', { name: 'Log in with a passkey' })).toBeVisible();
  await expect(form.getByLabel('Password')).toBeVisible();
  await veiled(page, accountDialog);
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

  // On the start page someone new sees "Log in" there; the other sections have the profile button.
  await page.goto('/#posts');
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
