/**
 * One tab at a time owns the encrypted device state (Web Lock `socialhub-device`, core.worker.ts).
 * A second tab browses freely, asks "Use here" only at a step that opens the device, and takes
 * over without a reload; the first tab goes passive. Stale holders (frozen or gone) are taken
 * over silently. Synthetic accounts only.
 */
import { test, expect, type Page } from '@playwright/test';
import { account, addContact, expectContact, mailCode, opened, signUp, signedIn } from './backend';

const passiveScreen = (page: Page) => page.getByRole('heading', { name: 'SocialHub is open in another tab' });
const useHereDialog = (page: Page) => page.getByRole('dialog', { name: 'SocialHub is open in another tab or window' });
const lockText = (page: Page) => page.getByText(/open in another tab|Close the other SocialHub tab/);

/** In a tab that isn't the owner: Log in → passkey step asks "Use here"; accept it. */
async function useHereFromLogin(page: Page) {
  await page.getByRole('button', { name: 'Sign up', exact: true }).click();
  await page.getByRole('tab', { name: 'Log in' }).click();
  await page.getByRole('form', { name: 'Log in' }).getByLabel('Email').fill(account('tabs-passkey').email);
  await page.getByRole('form', { name: 'Log in' }).getByRole('button', { name: 'Log in with a passkey' }).click();
  await expect(useHereDialog(page)).toBeVisible();
  await useHereDialog(page).getByRole('button', { name: 'Use here' }).click();
}

test('@engines a second tab browses and opens sign-up freely; Use here takes over and finishes sign-up', async ({ browser, context, page }) => {
  test.setTimeout(150_000);
  // Someone real in the public directory: on an empty server People rightly says no one is here yet.
  // (A routed answer did not reach the second tab in WebKit.)
  const listed = await browser.newContext();
  await signUp(await listed.newPage(), account('tabs-listed'));
  await listed.close();

  await page.goto('/#people');
  await opened(page);
  // The first tab must have the device before the second one starts, or that one rightly gets it.
  await expect.poll(() => page.evaluate(async () =>
    ((await navigator.locks.query()).held ?? []).some((lock) => lock.name === 'socialhub-device')), { timeout: 30_000 }).toBe(true);
  const second = await context.newPage();
  await second.goto('/#people');
  await opened(second);
  // Browsing and the sign-up sheet: no lock message anywhere.
  await expect(second.locator('.people-grid .profile-card').first()).toBeVisible();
  await second.goto('/#chats');
  await second.goto('/#people');
  await second.getByRole('button', { name: 'Sign up', exact: true }).click();
  const form = second.getByRole('form', { name: 'Sign up' });
  await expect(form.getByLabel('Email')).toBeVisible();
  await expect(lockText(second)).toHaveCount(0);
  await expect(lockText(page)).toHaveCount(0);

  // The first step that needs the device asks.
  const a = account('tabs');
  await form.getByLabel('Email').fill(a.email);
  const sent = Date.now();
  await form.getByRole('button', { name: 'Send code' }).click();
  await expect(useHereDialog(second)).toBeVisible();
  await second.screenshot({ path: test.info().outputPath('use-here-dialog.png') });
  // "Not now" changes nothing; asking again works.
  await useHereDialog(second).getByRole('button', { name: 'Not now' }).click();
  await expect(useHereDialog(second)).toHaveCount(0);
  await expect(passiveScreen(page)).toHaveCount(0);
  await form.getByRole('button', { name: 'Send code' }).click();
  await useHereDialog(second).getByRole('button', { name: 'Use here' }).click();

  // The first tab went passive; the second continues the same step without a reload.
  await expect(passiveScreen(page)).toBeVisible();
  await page.screenshot({ path: test.info().outputPath('passive-tab.png') });
  await form.getByLabel('Code from the email').fill(await mailCode(a.email, sent));
  await form.getByLabel('Username').fill(a.username);
  await form.getByLabel('Password', { exact: true }).fill(a.password);
  await form.getByLabel('Confirm password', { exact: true }).fill(a.password);
  await form.getByRole('button', { name: 'Create account' }).click();
  await signedIn(second, a);
});

test('Use here moves the device both ways without losing a write in flight', async ({ context, page }) => {
  const a = account('handover');
  await signUp(page, a);
  const second = await context.newPage();
  await second.goto('/#people');
  await opened(second);
  // The second tab looks signed out (the device is open in the first) and isn't blocked.
  await expect(second.locator('html[data-signed-in]')).toHaveCount(0);
  await expect(lockText(second)).toHaveCount(0);

  // A contact is being saved in the first tab while the second takes over.
  await page.goto('/#people');
  await page.getByRole('button', { name: 'Add contact', exact: true }).click();

  await page.getByRole('button', { name: 'Add a contact manually' }).click();
  const entry = page.getByRole('region', { name: 'Enter a contact' });
  await entry.getByLabel('Name', { exact: true }).fill('Robin Lee');
  await second.getByRole('button', { name: 'Sign up', exact: true }).click();
  await second.getByRole('tab', { name: 'Log in' }).click();
  await second.getByRole('form', { name: 'Log in' }).getByLabel('Email').fill(a.email);
  await second.getByRole('form', { name: 'Log in' }).getByRole('button', { name: 'Log in with a passkey' }).click();
  await expect(useHereDialog(second)).toBeVisible();
  await entry.getByRole('button', { name: 'Save contact' }).click();
  await useHereDialog(second).getByRole('button', { name: 'Use here' }).click();

  // The second tab opened the account (no reload, no login) with the write the first finished.
  await signedIn(second, a);
  await expect(passiveScreen(page)).toBeVisible();
  await expectContact(second, 'Robin Lee');
  await second.reload();
  await expectContact(second, 'Robin Lee');

  // A write in the second tab, then the passive first tab takes the device back.
  await addContact(second, { name: 'Sam Park' });
  await page.getByRole('button', { name: 'Use here' }).click();
  await expect(passiveScreen(second)).toBeVisible();
  await expect(passiveScreen(page)).toHaveCount(0);
  await signedIn(page, a);
  await expectContact(page, 'Sam Park');
  await expectContact(page, 'Robin Lee');
});

test('a lock held by a tab that never answers (gone without cleanup) is taken over silently', async ({ context, page }) => {
  // A same-origin page that holds the lock and runs none of SocialHub: like a tab killed by
  // the browser whose lock was never released.
  const zombie = await context.newPage();
  await zombie.goto('/robots.txt');
  await zombie.evaluate(() => new Promise<void>((held) => {
    void navigator.locks.request('socialhub-device', () => { held(); return new Promise<void>(() => {}); });
  }));
  const a = account('stale');
  await signUp(page, a);
  await expect(lockText(page)).toHaveCount(0);
  await expect(useHereDialog(page)).toHaveCount(0);
  expect(await zombie.evaluate(async () => (await navigator.locks.query()).held?.length ?? 0)).toBe(1);
});

test('a frozen tab is taken over on load, and after waking it goes passive without writing', async ({ context, page, browserName }) => {
  test.skip(browserName !== 'chromium', 'pausing a page needs the Chrome DevTools Protocol');
  const a = account('frozen');
  await signUp(page, a);
  await addContact(page, { name: 'Robin Lee' });
  // A suspended tab runs no script (iPhone Safari's background tabs). Headless pages are never
  // hidden, so Chrome's lifecycle freeze does nothing here; pausing the page's main thread is the
  // same for the other tab: no answer. Its worker keeps running and holding the lock.
  const cdp = await context.newCDPSession(page);
  await cdp.send('Debugger.enable');
  await cdp.send('Debugger.pause');

  const second = await context.newPage();
  await second.goto('/#people');
  await opened(second);
  // No question at all: the frozen holder didn't answer, so this tab opened the account.
  await signedIn(second, a);
  await expect(useHereDialog(second)).toHaveCount(0);
  await expect(lockText(second)).toHaveCount(0);
  await addContact(second, { name: 'Sam Park' });

  await cdp.send('Debugger.resume');
  await expect(passiveScreen(page)).toBeVisible();
  // The woken tab wrote nothing over the newer journal.
  await second.reload();
  await expectContact(second, 'Sam Park');
  await expectContact(second, 'Robin Lee');
});
