// Login against the real server (docs/specs/login.md): the same answer for an unknown address
// and a wrong password, the email code as the default second step, and "Password only" after
// a warning and the password.
import { test, expect } from '@playwright/test';
import { openSettings } from '../settings';
import { account, latestMailCode, logIn, openAccount, openGuestLogin, opened, signUp, signedIn } from './backend';

test('wrong password and unknown address look the same; the code comes only after the right password', async ({ browser }) => {
  const a = account('login');
  const one = await (await browser.newContext()).newPage();
  await signUp(one, a);

  const page = await (await browser.newContext()).newPage();
  await page.goto('/#people');
  await opened(page);
  await openGuestLogin(page);
  const form = page.getByRole('form', { name: 'Log in' });
  // The password field is always there, before anything is sent.
  await expect(form.getByLabel('Password')).toBeVisible();
  const answers: string[] = [];
  page.on('response', async (r) => {
    if (r.url().endsWith('/auth/login/password')) answers.push(`${r.status()} ${await r.text()}`);
  });
  for (const email of [a.email, `nobody-${a.email}`]) {
    await form.getByLabel('Email').fill(email);
    await form.getByLabel('Password').fill('not the right password');
    await form.getByRole('button', { name: 'Log in with password' }).click();
    await expect(form.getByRole('alert')).toHaveText('Wrong email or password.');
  }
  await expect.poll(() => answers.length).toBe(2);
  expect(answers[0]).toBe(answers[1]);
  await expect(form.getByLabel('Code from the email')).toHaveCount(0);

  await form.getByLabel('Email').fill(a.email);
  await form.getByLabel('Password').fill(a.password);
  await form.getByRole('button', { name: 'Log in with password' }).click();
  await expect(form.getByText(`We sent a 6-digit code to ${a.email}.`, { exact: false })).toBeVisible();
  await form.getByLabel('Code from the email').fill(latestMailCode(a.email));
  await form.getByRole('button', { name: 'Log in', exact: true }).click();
  await signedIn(page, a);
});

test('password only after the warning, and back on in one tap', async ({ browser }) => {
  const a = account('pwonly');
  const one = await (await browser.newContext()).newPage();
  await signUp(one, a);
  const menu = await openSettings(one, 'Security');
  // Login on a new device: a row with the current step that opens the three choices.
  const factor = menu.getByTestId('second-factor');
  const choices = one.getByRole('radiogroup', { name: 'Login on a new device' });
  await expect(factor).toContainText('Email code');
  await factor.click();
  await choices.getByText('Password only', { exact: true }).click();
  const dialog = one.getByRole('dialog', { name: 'Turn off the second step?' });
  await expect(dialog.getByText('Anyone with your password can log in to your account and read your messages. Not recommended.')).toBeVisible();
  await dialog.getByLabel('Your password').fill(a.password);
  await dialog.getByRole('button', { name: 'Turn off' }).click();
  await expect(factor).toContainText('Password only');
  await expect(menu.getByText('Anyone with your password can log in. Turn on a second step.')).toBeVisible();

  // A fresh browser: email and password, no code.
  const two = await (await browser.newContext()).newPage();
  await logIn(two, a);
  await expect(two.getByLabel('Code from the email')).toHaveCount(0);

  await factor.click();
  await choices.getByText('Email code', { exact: true }).click();
  await expect(factor).toContainText('Email code');
  const sheet = await openAccount(two);
  await expect(sheet).toBeVisible();
});
