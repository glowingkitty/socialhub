// GDPR in the public demo (guest, this device only): the four legal documents from the settings
// menu, the consent sheet and the landing footer; "Export my data" builds a valid ZIP offline
// with every category and the original media; "Delete account" wipes every trace on the device.
// Account export and deletion against a real server: tests/real/privacy.spec.ts.
import { test, expect, type Page } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { readZip } from '../../src/lib/privacy/zip';
import { openDeleteAccount, openSettings, type SettingsGroup } from '../settings';

async function openMenu(page: Page, group?: SettingsGroup) {
  // Opening a legal document keeps the menu open underneath.
  if (page.viewportSize()!.width <= 260 && !(await page.getByRole('dialog', { name: 'Settings' }).isVisible())) {
    await page.getByRole('button', { name: 'Switch section', exact: true }).click();
    await page.getByRole('button', { name: 'More', exact: true }).click();
  }
  await openSettings(page, group);
}

/** The operator details copied from the OpenMates imprint (docs/legal/imprint.md). */
const IMPRINT = ['Marco Bartsch', 'Sorauer Str. 19', '10997 Berlin', 'Germany', 'contact@openmates.org'];

test('imprint, terms, privacy and guidelines open from the settings menu and as pages', async ({ page }) => {
  await page.goto('/#people');
  for (const [name, heading] of [['Imprint', 'Imprint'], ['Terms of Use', 'Terms of Use'], ['Privacy Policy', 'Privacy Policy'], ['Community Guidelines', 'Community Guidelines']]) {
    await openMenu(page, 'Legal');
    await page.getByRole('dialog', { name: 'Settings', exact: true }).getByRole('link', { name, exact: true }).click();
    const dialog = page.getByRole('dialog', { name });
    await expect(dialog.getByRole('heading', { name: heading, level: 1 })).toBeVisible();
    await expect(dialog.getByText(/DRAFT for legal review/)).toBeVisible();
    await dialog.getByRole('button', { name: `Close ${name}` }).click();
  }
  await page.goto('/legal/imprint');
  const imprint = page.getByRole('article', { name: 'Imprint' });
  for (const line of IMPRINT) await expect(imprint.getByText(line, { exact: false }).first()).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  await page.getByRole('link', { name: 'Privacy Policy' }).click();
  await expect(page.getByRole('heading', { name: 'Privacy Policy', level: 1 })).toBeVisible();
  await expect(page.getByText(/Your messages, encrypted, for 30 days/)).toBeVisible();
});

test('the imprint is the OpenMates operator data and the policy names the same controller', () => {
  const imprint = readFileSync(new URL('../../../docs/legal/imprint.md', import.meta.url), 'utf8');
  for (const line of IMPRINT) expect(imprint).toContain(line);
  expect(imprint).toContain('DRAFT for legal review');
  const policy = readFileSync(new URL('../../../docs/legal/privacy-policy.md', import.meta.url), 'utf8');
  expect(policy).toContain('Marco Bartsch, Sorauer Str. 19, 10997 Berlin, Germany');
  for (const doc of ['imprint', 'privacy-policy']) {
    expect(readFileSync(new URL(`../../src/lib/legal/${doc}.md`, import.meta.url), 'utf8'), `${doc}: run scripts/sync-legal.sh`)
      .toBe(readFileSync(new URL(`../../../docs/legal/${doc}.md`, import.meta.url), 'utf8'));
  }
});

/** A guest's own data in every on-device category: contact with notes and photo, a chat, a local post with an image, consent, settings. */
async function seedGuestData(page: Page) {
  await page.goto('/#people');
  await expect(page.locator('[data-person-id]').first()).toBeVisible();
  await page.evaluate(async () => {
    const canvas = Object.assign(document.createElement('canvas'), { width: 32, height: 24 });
    const ctx = canvas.getContext('2d')!;
    ctx.fillStyle = '#3a7';
    ctx.fillRect(0, 0, 32, 24);
    const png = await new Promise<Blob>((resolve) => canvas.toBlob((b) => resolve(b!), 'image/png'));
    const put = (db: string, store: string, id: string, value: unknown) => new Promise<void>((resolve, reject) => {
      const open = indexedDB.open(db, 1);
      open.onupgradeneeded = () => open.result.createObjectStore(store);
      open.onsuccess = () => {
        const tx = open.result.transaction(store, 'readwrite');
        tx.objectStore(store).put(value, id);
        tx.oncomplete = () => { open.result.close(); resolve(); };
        tx.onerror = () => reject(tx.error);
      };
    });
    await put('socialhub-ui-demo-photos', 'photos', 'photo-privacy-test', png);
    await put('socialhub-ui-demo-posts', 'posts', 'post-privacy-test', {
      post: { id: 'post-privacy-test', authorId: 'me', text: 'Picnic by the canal', createdAt: new Date().toISOString() },
      media: [{ id: 'm1', kind: 'image', file: png, thumbnail: png, width: 32, height: 24 }],
    });
    // The app's own store (same module instance under the Vite dev server) saves the contact.
    const url = '/src/lib/demo.ts';
    const store = (await import(/* @vite-ignore */ url)) as { demo: { contacts: unknown[] }; saveDemo: () => void };
    store.demo.contacts.push({ id: 'contact-privacy-test', name: 'Robin Privacy', notes: 'Met at the seed swap', photoId: 'photo-privacy-test', email: '', phone: '+49 151 0000000', addedAt: '2026-11-28T10:00:00.000Z',
      accounts: [{ id: 'acc-1', platform: 'signal', kind: 'phone', raw: '+4915100000', href: null, label: 'Signal', addedAt: '2026-11-28T10:00:00.000Z', via: 'typed' }],
      meetingPlace: { name: 'Community garden', latitude: 52.5, longitude: 13.4, source: 'typed' } });
    store.saveDemo();
    localStorage.setItem('socialhub-local-profile', JSON.stringify({ username: 'robin_guest' }));
    localStorage.setItem('socialhub-consent', JSON.stringify({ acceptedAt: '2026-11-28T10:00:00.000Z', terms: '2026-12-07-draft', privacy: '2026-12-07-draft' }));
    localStorage.setItem('socialhub-appearance', 'dark');
    await (globalThis as any).__shFlush();
  });
  await page.reload();
  await expect(page.locator('[data-person-id]').first()).toBeVisible();
}

test('a guest exports everything on the device as a ZIP, offline', async ({ page, context }, info) => {
  await seedGuestData(page);
  await context.setOffline(true);
  await openMenu(page, 'Data: export and import');
  await page.getByRole('button', { name: 'Export my data' }).click();
  const dialog = page.getByRole('dialog', { name: 'Export my data' });
  await expect(dialog).toBeVisible();
  const download = page.waitForEvent('download');
  await dialog.getByRole('button', { name: 'Export', exact: true }).click();
  const file = await download;
  expect(file.suggestedFilename()).toMatch(/^socialhub-export-\d{4}-\d{2}-\d{2}\.zip$/);
  await expect(dialog.getByRole('status')).toContainText('Saved socialhub-export-');
  await page.screenshot({ path: info.outputPath('export-done.png') });
  const zip = await readZip(new Blob([readFileSync((await file.path())!)]));
  for (const path of ['export.json', 'index.html', 'README.txt']) expect(zip.has(path), path).toBe(true);
  const doc = JSON.parse(new TextDecoder().decode(zip.get('export.json')!));
  // Schema socialhub.export v1 (docs/specs/privacy.md).
  expect(doc).toMatchObject({ schema: 'socialhub.export', version: 1, kind: 'guest', server: null });
  expect(Object.keys(doc.device).sort()).toEqual(['chats', 'consent', 'contact_photos', 'contacts', 'encrypted_device_journal', 'events', 'posts', 'profile', 'settings', 'spaces', 'storage'].sort());
  expect(doc.device.profile.local_username).toBe('robin_guest');
  // A guest from before private names: the username is their name until edited.
  expect(doc.device.profile.local_name).toBe('robin_guest');
  expect(doc.device.consent).toMatchObject({ terms: '2026-12-07-draft', privacy: '2026-12-07-draft' });
  const robin = doc.device.contacts.find((c: { name: string }) => c.name === 'Robin Privacy');
  expect(robin).toMatchObject({ notes: 'Met at the seed swap', meetingPlace: { name: 'Community garden' } });
  expect(robin.accounts[0].platform).toBe('signal');
  expect(Array.isArray(doc.device.chats)).toBe(true);
  expect(doc.device.settings['socialhub-appearance']).toBe('dark');
  const post = doc.device.posts.find((p: { id: string }) => p.id === 'post-privacy-test');
  expect(post.text).toBe('Picnic by the canal');
  // Original media files, listed in `files` with their sizes.
  const photo = doc.device.contact_photos['photo-privacy-test'];
  expect(zip.get(photo)!.subarray(1, 4)).toEqual(new TextEncoder().encode('PNG'));
  expect(zip.has(post.media[0].file)).toBe(true);
  for (const f of doc.files) expect(zip.get(f.path)!.length, f.path).toBe(f.bytes);
  expect(new TextDecoder().decode(zip.get('index.html'))).toContain('Robin Privacy');
});

test('a guest deletes everything this device stored', async ({ page, context }, info) => {
  await seedGuestData(page);
  await expect.poll(() => page.evaluate(async () =>
    (await indexedDB.databases()).some(db => db.name === 'socialhub-diagnostics'))).toBe(true);
  await openMenu(page);
  await openDeleteAccount(page);
  const dialog = page.getByRole('dialog', { name: 'Delete account' });
  await expect(dialog.getByText('Messages you already sent stay on the devices of the people who received them.')).toBeVisible();
  await expect(dialog.getByRole('button', { name: 'Export my data first' })).toBeVisible();
  await page.screenshot({ path: info.outputPath('delete-confirm.png') });
  // Nothing happens without typing DELETE.
  await dialog.getByRole('button', { name: 'Delete', exact: true }).click();
  await expect(dialog.getByRole('alert')).toHaveText('Type DELETE to confirm.');
  await dialog.getByLabel('Type DELETE to confirm').fill('delete');
  await dialog.getByRole('button', { name: 'Delete', exact: true }).click();
  const done = page.getByRole('dialog', { name: 'Account deleted' });
  await expect(done.getByRole('heading', { name: 'Your data was deleted' })).toBeVisible();
  // A callback queued by the old page cannot persist the erased guest's data.
  await page.evaluate(async () => {
    const url = '/src/lib/demo.ts';
    const store = (await import(/* @vite-ignore */ url)) as { saveDemo: () => void };
    store.saveDemo();
  });
  const left = await page.evaluate(async () => ({
    keys: Object.keys(localStorage).filter((k) => k.startsWith('socialhub')),
    session: Object.keys(sessionStorage).filter((k) => k.startsWith('socialhub')),
    databases: ((await indexedDB.databases?.()) ?? []).map((d) => d.name).filter((n) => n?.startsWith('socialhub')),
  }));
  expect(left).toEqual({ keys: [], session: [], databases: [] });
  // Starting over is a fresh device: the sample data is back, the guest's own data is not.
  await done.getByRole('button', { name: 'Start over' }).click();
  await expect(page.locator('.section-stack')).toHaveAttribute('data-section', /^(home|people)$/);
  await page.goto('/#people');
  await expect(page.locator('[data-person-id]').first()).toBeVisible();
  expect(await page.evaluate(() => (globalThis as any).__shStored('socialhub-local-profile'))).toBeNull();
  expect(await page.evaluate(() => ((globalThis as any).__shStored('socialhub-ui-demo-v1') ?? '').includes('Robin Privacy'))).toBe(false);
  void context;
});
