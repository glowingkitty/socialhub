import { test, expect } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { inNewLook } from '../refined';
import { closeSettings, openSettings } from '../settings';
import { openPasskeys } from '../security';
import { account, addContact, cliDevice, enrollAuthenticator, mailCode, expectContact, logIn, opened, openGuestLogin, signUp, signedIn, openAccount } from './backend';

test('add a passkey, sign out, log in with it (PRF unlocks the account)', async ({ page, browserName }) => {
  test.skip(browserName !== 'chromium', 'virtual authenticator with PRF is a Chromium DevTools feature');
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('WebAuthn.enable');
  await cdp.send('WebAuthn.addVirtualAuthenticator', {
    options: { protocol: 'ctap2', ctap2Version: 'ctap2_1', transport: 'internal', hasResidentKey: true, hasUserVerification: true, isUserVerified: true, hasPrf: true, automaticPresenceSimulation: true },
  });
  await mockPlaces(page);
  const a = account('key');
  await signUp(page, a);
  await addContact(page, { name: 'Fia Holm' });

  // The server never receives the PRF output: watch every request body of the worker.
  const bodies: string[] = [];
  page.context().on('request', (r) => bodies.push(r.postData() ?? ''));

  await openAccount(page);
  const sheet = page.getByRole('dialog', { name: 'Account' });
  await sheet.getByRole('button', { name: 'Add a passkey' }).click();
  await expect(page.getByText('Passkey added. You can log in with it now.')).toBeVisible();
  expect(bodies.some((b) => b.includes('clientExtensionResults'))).toBe(false);

  // Settings → Security says how many there are.
  await sheet.getByRole('button', { name: 'Close', exact: true }).click();
  const security = await openSettings(page, 'Security');
  if (await inNewLook(page)) await expect(security.getByTestId('security-passkeys')).toContainText('1');
  await closeSettings(page);
  await openAccount(page);
  await sheet.getByRole('button', { name: 'Sign out' }).click();
  await expect(page.getByRole('heading', { name: 'SocialHub', exact: true })).toBeVisible();
  await expect(page.getByRole('dialog', { name: 'Before you sign out' })).toHaveCount(0);
  // Signing out removed this device's journal and key.
  const left = await page.evaluate(async () => {
    // Sign-out deletes the whole database. Never open it when it is missing: that would create an
    // empty one before the fresh page creates its stores, and the app then fails to start.
    if (!(await indexedDB.databases()).some((info) => info.name === 'socialhub-device-v1')) return 0;
    const db = await new Promise<IDBDatabase>((resolve) => {
      const r = indexedDB.open('socialhub-device-v1');
      r.onsuccess = () => resolve(r.result);
    });
    try {
      if (!db.objectStoreNames.contains('journal')) return 0;
      return await new Promise((resolve) => {
        const r = db.transaction('journal').objectStore('journal').count();
        r.onsuccess = () => resolve(r.result);
      });
    } finally {
      db.close();
    }
  });
  expect(left).toBe(0);

  let assertions = 0;
  cdp.on('WebAuthn.credentialAsserted', () => { assertions++; });
  await openGuestLogin(page);
  const form = page.getByRole('form', { name: 'Log in' });
  // Discoverable: no email; one assertion finds the account, one gets the PRF output.
  await form.getByRole('button', { name: 'Log in with a passkey' }).click();
  await signedIn(page, a);
  expect(assertions).toBe(2);
  expect(bodies.some((body) => body.includes('clientExtensionResults'))).toBe(false);
  await expectContact(page, 'Fia Holm');

  await openAccount(page);
  await sheet.getByRole('button', { name: 'Sign out' }).click();
  await openGuestLogin(page);
  await page.getByText('Forgot your password?', { exact: true }).click();
  const recovery = page.getByRole('form', { name: 'Recover your account' });
  await recovery.getByLabel('Email', { exact: true }).fill(a.email);
  const started = Date.now();
  await recovery.getByRole('button', { name: 'Send code', exact: true }).click();
  await recovery.getByLabel('Code from the email').fill(await mailCode(a.email, started));
  await recovery.getByLabel('New password', { exact: true }).fill('a passkey-recovered password 42');
  await recovery.getByLabel('Confirm password').fill('a passkey-recovered password 42');
  await recovery.getByRole('button', { name: 'Reset with a passkey' }).click();
  await signedIn(page, a);
  await expectContact(page, 'Fia Holm');

  await openSettings(page, 'Security');
  const keys = await openPasskeys(page);
  await keys.getByRole('button', { name: 'Rename passkey' }).click();
  const rename = page.getByRole('dialog', { name: 'Rename passkey' });
  await rename.getByLabel('Passkey name').fill('Travel key');
  await rename.getByRole('button', { name: 'Rename passkey' }).click();
  await expect(keys.getByText('Travel key', { exact: true })).toBeVisible();
  expect(bodies.some((body) => body.includes('Travel key'))).toBe(false);

  await keys.getByRole('button', { name: 'Remove passkey' }).click();
  const remove = page.getByRole('dialog', { name: 'Remove passkey' });
  await remove.getByRole('button', { name: 'Remove passkey' }).click();
  await expect(page.getByText('Travel key', { exact: true })).toHaveCount(0);
  await closeSettings(page);

  await page.goto('/#people');
  await openAccount(page);
  await sheet.getByRole('button', { name: 'Sign out' }).click();
  await page.getByRole('dialog', { name: 'Before you sign out' }).getByRole('button', { name: 'Sign out anyway' }).click();
  await openGuestLogin(page);
  await form.getByRole('button', { name: 'Log in with a passkey' }).click();
  await expect(form.getByRole('alert')).toBeVisible();

});

test('posts from this account appear in its profile across devices', async ({ page }) => {
  const a = account('post');
  await signUp(page, a);
  // Posting needs a validated paid profile; development servers grant it on request (the CLI
  // is a second device of this account).
  const cli = cliDevice();
  await cli.login(a.email);
  cli.run(['development-entitlement']);
  await page.goto('/#posts');
  await page.getByRole('button', { name: 'Create post', exact: true }).click();
  const dialog = page.getByRole('form', { name: 'Create a post' });
  await dialog.getByRole('textbox', { name: 'Your post' }).fill('First real post from the WASM core.');
  await dialog.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(page.getByText('Post shared.')).toBeVisible();
  await expect(page.locator('[data-pinned-post]')).toContainText('First real post from the WASM core.');

  // Another device of the account posts; the browser reads it after a reload.
  cli.run(['post', 'Posted from the CLI.', '--audience', 'met']);
  await page.reload();
  await opened(page);
  await expect(page.locator('[data-pinned-post]')).toContainText('Posted from the CLI.');
  const id = await page.locator('[data-pinned-post]').getAttribute('data-post-id');
  await page.goto(`/profile/own/posts/${id}?comments=1#posts`);
  // Wide screens show the post twice (the profile list and the detail pane beside it); check the pane.
  await expect(page.locator('article').filter({ hasText: 'Posted from the CLI.' }).last()).toBeVisible();
  await expect(page.locator('article').filter({ hasText: 'First real post from the WASM core.' })).toBeVisible();
});

test('a passkey whose setup never finished explains itself and can be replaced', async ({ page, browserName }) => {
  test.skip(browserName !== 'chromium', 'virtual authenticator is a Chromium DevTools feature');
  const cdp = await page.context().newCDPSession(page);
  await cdp.send('WebAuthn.enable');
  // No PRF: the passkey is created, but its unlock step fails (owner bug, 3 Dec 2026).
  const { authenticatorId } = await cdp.send('WebAuthn.addVirtualAuthenticator', {
    options: { protocol: 'ctap2', ctap2Version: 'ctap2_1', transport: 'internal', hasResidentKey: true, hasUserVerification: true, isUserVerified: true, hasPrf: false, automaticPresenceSimulation: true },
  });
  const a = account('half');
  await signUp(page, a);
  const secret = await enrollAuthenticator(page);
  await openAccount(page);
  const sheet = page.getByRole('dialog', { name: 'Account' });
  await sheet.getByRole('button', { name: 'Add a passkey' }).click();
  await expect(page.getByText('This passkey can’t unlock your account here (no PRF support).')).toBeVisible();

  await sheet.getByRole('button', { name: 'Sign out' }).click();
  // No passkey or recovery key: sign-out asks to protect the account first (docs/specs/login.md).
  await page.getByRole('dialog', { name: 'Before you sign out' }).getByRole('button', { name: 'Sign out anyway' }).click();
  await expect(page.getByRole('heading', { name: 'SocialHub', exact: true })).toBeVisible();
  await openGuestLogin(page);
  const form = page.getByRole('form', { name: 'Log in' });
  await form.getByRole('button', { name: 'Log in with a passkey' }).click();
  await expect(page.getByText(/never fully set up/)).toBeVisible();

  // The same device can make a working passkey afterwards (the unfinished one is not excluded).
  await cdp.send('WebAuthn.removeVirtualAuthenticator', { authenticatorId });
  await cdp.send('WebAuthn.addVirtualAuthenticator', {
    options: { protocol: 'ctap2', ctap2Version: 'ctap2_1', transport: 'internal', hasResidentKey: true, hasUserVerification: true, isUserVerified: true, hasPrf: true, automaticPresenceSimulation: true },
  });
  await page.getByRole('dialog', { name: 'SocialHub account' }).getByRole('button', { name: 'Close', exact: true }).click();
  await logIn(page, a, secret);
  await openAccount(page);
  await page.getByRole('dialog', { name: 'Account' }).getByRole('button', { name: 'Add a passkey' }).click();
  await expect(page.getByText('Passkey added. You can log in with it now.')).toBeVisible();
});
