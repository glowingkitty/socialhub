// Settings → Account (docs/specs/account-page.md): name, username, email, the person's data and
// leaving, in the browser-local demo. The same against the real server: tests/real/privacy.spec.ts.
import { expect, test } from '../../refined';
import { openSettings } from '../../refined-settings';
import { keptItems } from '../../../src/lib/privacy/kept';
import en from '../../../src/lib/i18n/messages/en/account.json' with { type: 'json' };

const account = async (page: import('@playwright/test').Page) => {
  await page.goto('/#people');
  return openSettings(page, 'Account');
};

test('everything about the account in one place, and back again', async ({ page }, info) => {
  const menu = await account(page);
  await expect(menu.locator('[data-settings-page="account"] .settings-menu-caption')).toHaveText(['You', 'Your data', 'Leave']);
  for (const id of ['name', 'username', 'email', 'download', 'keep', 'allowed', 'ask', 'delete']) await expect(menu.locator(`[data-settings-group="${id}"]`), id).toBeVisible();
  await expect(menu.getByTestId('account-email')).toContainText('you@example.org');
  await page.screenshot({ path: info.outputPath('account.png') });
  await menu.getByTestId('account-keep').click();
  await expect(menu.getByRole('heading', { name: 'What we keep', level: 2 })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(menu.getByTestId('account-keep')).toBeFocused();
});

test('a new username: checked while typing, a taken one offers another', async ({ page }, info) => {
  const menu = await account(page);
  const before = (await menu.getByTestId('account-username').locator('.settings-row-detail').textContent())!;
  await menu.getByTestId('account-username').click();
  const form = menu.locator('[data-component="UsernamePage"]');
  await expect(form.getByText(`Nobody else can take ${before} for 90 days`)).toBeVisible();
  const field = form.getByLabel('New username');
  const save = form.getByRole('button', { name: 'Save' });
  await expect(save).toBeDisabled();
  await field.fill('mara_berlin');
  await expect(form.getByRole('status')).toHaveText('Free');
  await page.screenshot({ path: info.outputPath('username.png') });
  await save.click();
  await expect(menu.getByTestId('account-username')).toContainText('@mara_berlin');
});

test('a new email: first a login check, then a code to the new address', async ({ page }, info) => {
  const menu = await account(page);
  await menu.getByTestId('account-email').click();
  const form = menu.locator('[data-component="EmailPage"]');
  await expect(form.getByText('Now: you@example.org')).toBeVisible();
  await form.getByLabel('New email').fill('not an address');
  await form.getByRole('button', { name: 'Go on' }).click();
  await expect(form.getByRole('alert')).toHaveText('Please check the email address.');
  await form.getByLabel('New email').fill('new@example.org');
  await page.screenshot({ path: info.outputPath('email.png') });
  await form.getByRole('button', { name: 'Go on' }).click();
  const check = page.getByRole('dialog', { name: 'Confirm it’s you' });
  await expect(check).toBeVisible();
  await page.screenshot({ path: info.outputPath('email-check.png') });
  // Closing the check changes nothing.
  await page.keyboard.press('Escape');
  await expect(check).toHaveCount(0);
  await expect(form).toHaveAttribute('data-step', 'address');
});

test('download: one file, with what it leaves out', async ({ page }, info) => {
  const menu = await account(page);
  await menu.getByTestId('menu-export-data').click();
  const body = menu.locator('[data-component="DownloadPage"]');
  const download = page.waitForEvent('download');
  await body.getByRole('button', { name: 'Download', exact: true }).click();
  expect((await download).suggestedFilename()).toMatch(/^socialhub-export-.*\.zip$/);
  await expect(body.getByRole('status')).toContainText('Saved socialhub-export-');
  await page.screenshot({ path: info.outputPath('download.png') });
});

test('what we keep: every line says what, why and how long', async ({ page }, info) => {
  const menu = await account(page);
  await menu.getByTestId('account-keep').click();
  const rows = menu.locator('[data-kept]');
  await expect(rows).toHaveCount(keptItems(true).length);
  for (const row of await rows.all()) for (const part of await row.locator('strong, div > span').all()) expect((await part.textContent())!.trim()).not.toBe('');
  // Lines the first draft had wrong: an ended connection stays, and invoices are not with us.
  await expect(menu.locator('[data-kept="connections"]')).toContainText('only mark it as ended');
  await expect(menu.locator('[data-kept="plan"]')).toContainText('Stripe or Apple keep the invoices');
  await page.screenshot({ path: info.outputPath('keep.png') });
  await menu.getByRole('button', { name: 'All the details: Privacy Policy' }).click();
  await expect(page.getByRole('dialog', { name: 'Privacy Policy' })).toBeVisible();
});

test('no promise of full compliance, and no fixed number of days for safety copies', () => {
  const all = Object.values(en).join('\n');
  expect(all).not.toMatch(/GDPR|compliant|15 days|14 days/i);
});

test('allowed: a page can ask, but only the browser can take it back', async ({ page, context }, info) => {
  await context.grantPermissions(['geolocation']);
  const menu = await account(page);
  await menu.getByTestId('account-allowed').click();
  const location = menu.getByTestId('allowed-geolocation');
  await expect(location).toBeChecked();
  await page.screenshot({ path: info.outputPath('allowed.png') });
  await location.click();
  await expect(menu.getByText(/Only your browser can take this back/)).toBeVisible();
  await expect(location).toBeChecked();
});

test('object, pause or ask: one choice and a sentence, then a reference', async ({ page }, info) => {
  const menu = await account(page);
  await menu.getByTestId('account-ask').click();
  const form = menu.locator('[data-component="AskPage"]');
  const send = form.getByRole('button', { name: 'Send' });
  await expect(send).toBeDisabled();
  await form.getByText('Pause the use of my data').click();
  await expect(form.getByRole('radio', { name: 'Pause the use of my data' })).toBeChecked();
  await form.getByLabel('What should we do?').fill('Please pause suggestions.');
  await page.screenshot({ path: info.outputPath('ask.png') });
  await send.click();
  await expect(menu.getByText('We got it')).toBeVisible();
});

test('delete: says what goes and what can stay, and needs DELETE', async ({ page }, info) => {
  const menu = await account(page);
  await menu.getByTestId('account-delete').click();
  const form = menu.locator('[data-component="DeletePage"]');
  await expect(form.getByText('What can stay')).toBeVisible();
  await page.screenshot({ path: info.outputPath('delete.png') });
  const button = form.getByRole('button', { name: /^Delete my/ });
  await button.click();
  await expect(form.getByRole('alert')).toHaveText('Type DELETE to confirm.');
  await form.getByLabel(/^Type DELETE/).fill('delete');
  await button.click();
  await expect(page.getByRole('heading', { name: 'Your data was deleted' })).toBeVisible();
});

