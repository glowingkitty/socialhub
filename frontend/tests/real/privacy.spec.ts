// GDPR for an account against the real server: "Export my data" downloads the server's data
// decrypted on the device; "Delete account" needs re-authentication (here: an emailed code),
// deletes the account, wipes the browser and sends a confirmation (development mailbox).
import { test, expect, type Page } from '@playwright/test';
import { execFileSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { readZip } from '../../src/lib/privacy/zip';
import { MAILBOX, acceptProfileSheet, account, addContact, guestName, mailCode, opened, signUp, openAccount } from './backend';
import { mockPlaces } from '../contact-helpers';
import { API_URL } from '../../playwright.real.config';
import { confirmDeletion, exportData, openSettings } from '../settings';

async function openMenu(page: Page, group?: Parameters<typeof openSettings>[1]) {
  await openSettings(page, group);
}
/** The newest development-mailbox message `<prefix>…` to `email`. */
async function mail(prefix: string, email: string, after: number) {
  let found: { subject: string; body: string } | null = null;
  await expect.poll(() => {
    if (!existsSync(MAILBOX)) return false;
    const hits = readdirSync(MAILBOX).filter((f) => f.startsWith(prefix)).map((f) => path.join(MAILBOX, f))
      .filter((f) => statSync(f).mtimeMs >= after - 1000)
      .map((f) => JSON.parse(readFileSync(f, 'utf8')) as { email: string; subject: string; body: string })
      .filter((m) => m.email === email);
    found = hits.at(-1) ?? null;
    return !!found;
  }, { message: `${prefix} mail for ${email}` }).toBe(true);
  return found!;
}

const sql = (statement: string) => execFileSync('psql', ['-h', '127.0.0.1', '-p', '5457', '-U', 'socialhub', '-d', 'socialhub', '-Atc', statement],
  { env: { ...process.env, PGPASSWORD: 'development-only-socialhub' }, encoding: 'utf8' }).trim();

/** Every table of the server that still has the text anywhere in a row. */
function tablesWith(text: string): string[] {
  if (!/^[\w@.+-]+$/.test(text)) throw new Error('unsafe text');
  const tables = sql("SELECT tablename FROM pg_tables WHERE schemaname='public' ORDER BY 1").split('\n');
  return sql(tables.map((t) => `SELECT '${t}' WHERE EXISTS (SELECT 1 FROM "${t}" x WHERE strpos(x::text, '${text}') > 0)`).join(' UNION ALL '))
    .split('\n').filter(Boolean).sort();
}
/** What may still name a deleted person here (docs/specs/privacy.md): the marker and a change counter. */
const KEPT = ['account_tombstones', 'outbox'];

test('an account exports its server data and deletes itself after re-authenticating', async ({ page }, info) => {
  await mockPlaces(page);
  const a = account('gdpr');
  await signUp(page, a);
  await addContact(page, { name: 'Robin Export', phone: '+49 151 7654321', notes: 'Met at the repair café.' });
  // Export: server data decrypted on the device.
  const file = await exportData(page);
  const zip = await readZip(new Blob([readFileSync((await file.path())!)]));
  const doc = JSON.parse(new TextDecoder().decode(zip.get('export.json')!));
  expect(doc).toMatchObject({ schema: 'socialhub.export', version: 1, kind: 'account' });
  expect(doc.server.server).toMatchObject({ schema: 'socialhub.server-export', version: 1, identity: { email: a.email, username: a.username } });
  for (const section of ['sessions', 'devices', 'encrypted_records', 'connections', 'posts', 'likes', 'following', 'events', 'spaces', 'reports_filed', 'reports_about_you', 'metadata_kept',
    'subscriptions', 'crossposts', 'scheduled_messages', 'contact_invites', 'moderation_log', 'left_out'])
    expect(Array.isArray(doc.server.server[section]), section).toBe(true);
  const accountId: string = doc.server.server.identity.id;
  expect(JSON.stringify(doc.server.decrypted.contacts)).toContain('Robin Export');
  expect(JSON.stringify(doc.server.decrypted.contacts)).toContain('Met at the repair café.');

  // Delete: explanation, confirmation, then re-authentication.
  await confirmDeletion(page, 'account');
  const dialog = page.getByRole('dialog', { name: 'Delete account' });
  await expect(dialog.getByText('Confirm it’s you.')).toBeVisible();
  await dialog.getByRole('radio', { name: 'Code by email' }).check();
  const sent = Date.now();
  await dialog.getByRole('button', { name: /Send a code to/ }).click();
  const code = (await mail('delete-code-', a.email, sent)).body.match(/\b\d{6}\b/)![0];
  await dialog.getByLabel('Code from the email').fill(code === '000000' ? '111111' : '000000');
  await dialog.getByRole('button', { name: 'Delete account' }).click();
  await expect(dialog.getByRole('alert')).toHaveText('That code is wrong or expired. Request a new one.');
  await dialog.getByLabel('Code from the email').fill(code);
  await page.screenshot({ path: info.outputPath('delete-reauth.png') });
  await dialog.getByRole('button', { name: 'Delete account' }).click();
  const done = page.getByRole('dialog', { name: 'Account deleted' });
  await expect(done.getByRole('heading', { name: 'Your account was deleted' })).toBeVisible({ timeout: 20_000 });
  const confirmation = await mail('deleted-', a.email, sent);
  expect(confirmation.subject).toContain('deleted');
  const left = await page.evaluate(async () => ({
    keys: Object.keys(localStorage).filter((k) => k.startsWith('socialhub')),
    databases: ((await indexedDB.databases?.()) ?? []).map((d) => d.name).filter((n) => n?.startsWith('socialhub')),
  }));
  expect(left).toEqual({ keys: [], databases: [] });
  const tombstone = await (await fetch(`${API_URL}/accounts/${accountId}/deleted`)).json();
  expect(tombstone).toEqual({ deleted: true });
  expect(tablesWith(a.email)).toEqual([]);
  expect(tablesWith(a.username)).toEqual([]);
  expect(tablesWith(accountId).filter((t) => !KEPT.includes(t))).toEqual([]);
});

test('an online guest exports and deletes the identity on the server', async ({ page }) => {
  await mockPlaces(page);
  await page.goto('/#people');
  await opened(page);
  // The connection code shows at once (made on the device); the server identity follows.
  const online = () => Number(sql('SELECT count(*) FROM accounts WHERE device_origin'));
  const before = online();
  await page.getByRole('button', { name: 'Share your profile' }).first().click();
  await acceptProfileSheet(page, guestName('gdpr'));
  await expect(page.getByRole('img', { name: 'Your SocialHub connection QR code' })).toBeVisible({ timeout: 30_000 });
  await expect.poll(online, { timeout: 30_000 }).toBeGreaterThan(before);
  await page.getByRole('button', { name: 'Close share profile' }).click();
  const file = await exportData(page);
  const zip = await readZip(new Blob([readFileSync((await file.path())!)]));
  const doc = JSON.parse(new TextDecoder().decode(zip.get('export.json')!));
  expect(doc).toMatchObject({ schema: 'socialhub.export', version: 1, kind: 'guest' });
  expect(doc.server.server.left_out.length).toBeGreaterThan(0);
  const guestId: string = doc.server.server.identity.id;
  expect(tablesWith(guestId)).toContain('accounts');
  await confirmDeletion(page, 'guest');
  await expect(page.getByRole('dialog', { name: 'Account deleted' }).getByRole('heading', { name: 'Your data was deleted' })).toBeVisible({ timeout: 20_000 });
  expect(tablesWith(guestId).filter((t) => !KEPT.includes(t))).toEqual([]);
});

test('username, email and a question: changed in Settings, Account', async ({ page }) => {
  await page.addInitScript(() => localStorage.setItem('socialhub-design', 'refined'));
  await mockPlaces(page);
  const a = account('change');
  await signUp(page, a);
  const id = sql(`SELECT id FROM accounts WHERE email='${a.email}'`);
  const now = (column: 'username' | 'email') => sql(`SELECT ${column} FROM accounts WHERE id='${id}'`);
  const open = async (row: string) => (await openSettings(page, 'Account and profile')).getByTestId(row).click();

  const username = `n${a.username}`.slice(0, 24);
  await open('account-username');
  const names = page.locator('[data-component="UsernamePage"]');
  await names.getByLabel('New username').fill(username);
  await expect(names.getByRole('status')).toHaveText('Free', { timeout: 15_000 });
  await names.getByRole('button', { name: 'Save' }).click();
  await expect.poll(() => now('username'), { timeout: 15_000 }).toBe(username);
  await expect(page.getByTestId('account-username')).toContainText(`@${username}`);

  // The sign-up's own login check is over: the address asks for a new one.
  sql(`UPDATE account_devices SET reauth_until=NULL WHERE account_id='${id}'`);
  sql(`UPDATE login_sessions SET reauth_until=NULL WHERE account_id='${id}'`);
  const email = `new-${a.email}`;
  const start = Date.now();
  const seen = () => new Set(readdirSync(MAILBOX));
  await page.getByTestId('account-email').click();
  const form = page.locator('[data-component="EmailPage"]');
  await expect(form.getByText(`Now: ${a.email}`)).toBeVisible();
  await form.getByLabel('New email').fill(email);
  await form.getByRole('button', { name: 'Go on' }).click();
  const check = page.locator('[data-component="ReauthDialog"]');
  const byEmail = check.getByRole('radio', { name: 'Code by email' });
  await expect(check.getByRole('button', { name: 'Confirm', exact: true })).toBeVisible();
  if (await byEmail.count()) await byEmail.check();
  const before = seen();
  await check.getByRole('button', { name: /Send a code to/ }).click();
  await check.getByLabel('Code from the email').fill(await mailCode(a.email, start, before));
  await check.getByRole('button', { name: 'Confirm', exact: true }).click();
  await expect(form).toHaveAttribute('data-step', 'code', { timeout: 15_000 });
  expect(now('email')).toBe(a.email);
  await form.getByLabel('Code from the email').fill(await mailCode(email, start));
  await form.getByRole('button', { name: 'Use this address' }).click();
  await expect.poll(() => now('email'), { timeout: 15_000 }).toBe(email);
  await expect(page.getByTestId('account-email')).toContainText(email);

  await page.getByTestId('account-ask').click();
  const ask = page.locator('[data-component="AskPage"]');
  await ask.getByRole('radio', { name: 'Pause the use of my data' }).check();
  await ask.getByLabel('What should we do?').fill('Please pause suggestions.');
  await ask.getByRole('button', { name: 'Send' }).click();
  await expect(ask.getByText('We got it')).toBeVisible({ timeout: 15_000 });
  expect(sql(`SELECT kind||':'||status FROM data_requests WHERE account_id='${id}'`)).toBe('pause:open');

  // The device still opens its data after both changes.
  await page.reload();
  await opened(page);
  await openSettings(page, 'Account and profile');
  await expect(page.getByTestId('account-username')).toContainText(`@${username}`);
  await expect(page.getByTestId('account-email')).toContainText(email);
});

test('signing out clears this browser completely', async ({ page }) => {
  await mockPlaces(page);
  const a = account('signout');
  await signUp(page, a);
  await addContact(page, { name: 'Robin Signout', phone: '+49 151 1112223' });
  expect(await page.evaluate(() => (globalThis as any).__shStored('socialhub-local-profile'))).not.toBeNull();
  await openAccount(page);
  await page.getByRole('dialog', { name: 'Account' }).getByRole('button', { name: 'Sign out' }).click();
  // No passkey or recovery key: sign-out asks to protect the account first (docs/specs/login.md).
  await page.getByRole('dialog', { name: 'Before you sign out' }).getByRole('button', { name: 'Sign out anyway' }).click();
  await expect(page.getByRole('heading', { name: 'SocialHub', exact: true })).toBeVisible();
  const left = await page.evaluate(async () => {
    // The signed-out page caches the public People directory again (public fields only, keyed
    // "public:<city>"); the account's own cache is gone.
    const publicDirectory = (k: string) => k === 'socialhub-directory-v1' && String(JSON.parse(localStorage.getItem(k) ?? '{}').key).startsWith('public:');
    const keys = Object.keys(localStorage).filter((k) => k.startsWith('socialhub') && !['socialhub-appearance', 'socialhub-palette'].includes(k) && !publicDirectory(k));
    const db = await new Promise<IDBDatabase>((resolve) => {
      const r = indexedDB.open('socialhub-device-v1');
      r.onsuccess = () => resolve(r.result);
    });
    const count = (store: string) => new Promise<number>((resolve) => {
      if (!db.objectStoreNames.contains(store)) return resolve(0);
      const r = db.transaction(store).objectStore(store).count();
      r.onsuccess = () => resolve(r.result);
    });
    return { keys, journal: await count('journal'), keyRows: await count('keys') };
  });
  // The fresh page may write a new device key and its display defaults (palette, appearance);
  // the old key, the journal, the profile, consent and everything else are gone.
  expect(left.keys).toEqual([]);
  expect(left.journal).toBe(0);
  expect(await page.evaluate(() => localStorage.getItem('socialhub-consent'))).toBeNull();
});
