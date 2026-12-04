import { test, expect } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { account, addContact, captureCoreTimings, openContact, signUp, signedInMarker } from './backend';

test('@engines signup, add a contact with photo, reload restores it, edit and delete', async ({ page }, info) => {
  await mockPlaces(page);
  const timings = captureCoreTimings(page);
  const a = account('web');
  await signUp(page, a);

  // No contacts yet: other accounts' public profiles (the People directory,
  // docs/specs/message-requests.md) come first, then the fixture people as marked demo filler
  // (demo-filler.ts) once the last directory page is in. No dummy precedes a real card.
  const lena = page.locator('[data-person-id="lena"] .profile-card');
  for (let i = 0; i < 40 && !(await lena.count()); i++) {
    const more = page.getByTestId('directory-more');
    if (await more.count()) await more.scrollIntoViewIfNeeded().catch(() => {});
    else await page.mouse.wheel(0, 2000);
    await page.waitForTimeout(250);
  }
  await expect(lena.locator('.dummy-label')).toHaveText('Dummy');
  const dummies = await page.locator('.people-grid .profile-card').evaluateAll((cards) => cards.map((card) => !!card.querySelector('.dummy-label')));
  expect(dummies.slice(dummies.indexOf(true)).every(Boolean)).toBe(true);

  const pane = await addContact(page, { name: 'Robin Lee', phone: '+49 151 2345678', city: 'Lisbon, Portugal', photo: true, email: 'robin@example.test', notes: 'Met on the train.' });
  await expect(pane.getByRole('img', { name: 'Photo of Robin Lee' })).toBeVisible();
  // No home city is looked up on its own (F22): only the typed Lisbon.
  await expect(pane.getByText('Lives in Lisbon, Portugal')).toBeVisible();
  await expect(pane.getByText('Saved to your account, end-to-end encrypted.')).toBeVisible();

  // Nothing readable lands in page storage: localStorage has no contact data, IndexedDB holds
  // only the core's encrypted journal and the wrapped master key.
  const storage = await page.evaluate(async () => {
    const local = JSON.stringify({ ...localStorage });
    const db = await new Promise<IDBDatabase>((resolve) => {
      const r = indexedDB.open('socialhub-device-v1');
      r.onsuccess = () => resolve(r.result);
    });
    const read = (store: string, key: string) =>
      new Promise<unknown>((resolve) => {
        const r = db.transaction(store).objectStore(store).get(key);
        r.onsuccess = () => resolve(r.result);
      });
    const record = String(await read('journal', 'record'));
    const master = await read('keys', 'master');
    const device = (await read('keys', 'device')) as CryptoKey;
    return { local, record, hasMaster: !!master, extractable: device?.extractable };
  });
  expect(storage.local).not.toContain('Robin');
  expect(storage.record).toContain('"envelope"');
  expect(storage.record).not.toContain('Robin');
  expect(storage.record).not.toContain('2345678');
  expect(storage.hasMaster).toBe(true);
  expect(storage.extractable).toBe(false);

  // Reload: the device reopens from its journal without asking for the password.
  await page.reload();
  const again = await openContact(page, 'Robin Lee');
  await expect(again.getByRole('link', { name: /Call \+49 151 2345678/ })).toBeVisible();
  await expect(again.getByRole('img', { name: 'Photo of Robin Lee' })).toBeVisible();
  await expect(again.getByText('Met on the train.')).toBeVisible();
  await page.screenshot({ path: info.outputPath('synchronized-contact.png') });

  // Edit, then delete.
  await again.getByRole('button', { name: 'Edit contact' }).click();
  const edit = page.getByRole('region', { name: 'Edit contact' });
  await edit.getByLabel('Name', { exact: true }).fill('Robin Lee-Winter');
  await edit.getByRole('button', { name: 'Save contact' }).click();
  const edited = page.getByRole('region', { name: 'Contact details' });
  await expect(edited.getByRole('heading', { name: 'Robin Lee-Winter' })).toBeVisible();
  await edited.getByRole('button', { name: 'Delete contact' }).click();
  await edited.getByRole('button', { name: 'Delete Robin Lee-Winter' }).click();
  await expect(page.getByText('Contact deleted from your account.')).toBeVisible();
  await page.reload();
  await expect(signedInMarker(page)).toBeAttached();
  await expect(page.getByText('Robin Lee-Winter')).toHaveCount(0);

  // WASM load time of this engine (reported in the CI job summary).
  expect(timings.length).toBeGreaterThan(0);
  await info.attach('core-timings', { body: JSON.stringify({ project: info.project.name, timings }), contentType: 'application/json' });
});
