import { Buffer } from 'node:buffer';
import { expect, openRefined, test } from '../refined';
import { events, healthy, listen } from '../helpers';

// "Introduce yourself" (owner, 1 Jan 2027): the one sheet before anything that needs a guest profile.
const file = { name: 'me.png', mimeType: 'image/png', buffer: Buffer.from('preview') };

test('the button finishes the action once picture, name and consent are there', async ({ page }) => {
  await openRefined(page, 'IntroduceYourselfSheet');
  await listen(page);
  const sheet = page.getByRole('dialog', { name: 'Introduce yourself' });
  await expect(sheet.getByText('Asked only once.')).toBeVisible();
  await expect(sheet.getByRole('listitem')).toHaveText(['End-to-end encrypted', 'Only seen by people you meet or message.']);
  const send = sheet.getByRole('button', { name: 'Send to Lena' });
  await expect(sheet.getByRole('checkbox')).not.toBeChecked();
  await expect(send).toBeDisabled();
  await sheet.locator('input[type=file]').setInputFiles(file);
  await expect(sheet.getByRole('img', { name: 'Your picture' })).toBeVisible();
  await sheet.getByLabel('What do people call you?').fill('  Robin ');
  await expect(send).toBeDisabled();
  await sheet.getByRole('checkbox').check();
  await send.click();
  await expect.poll(() => events(page)).toEqual(['submit:Robin:picture']);
  await healthy(page);
});

test('a picture without a face is refused with the reason, and the button stays off', async ({ page }) => {
  await openRefined(page, 'IntroduceYourselfSheet', 'refused');
  const sheet = page.getByRole('dialog', { name: 'Introduce yourself' });
  await sheet.getByLabel('What do people call you?').fill('Robin');
  await sheet.getByRole('checkbox').check();
  await sheet.locator('input[type=file]').setInputFiles(file);
  await expect(sheet.getByRole('alert')).toContainText('clearly see a face');
  await expect(sheet.getByRole('button', { name: 'Send to Lena' })).toBeDisabled();
});

test('without a face picture: Lockdown mode is offered, and with it neither picture nor name is needed', async ({ page }) => {
  await openRefined(page, 'IntroduceYourselfSheet');
  await listen(page);
  await page.getByRole('button', { name: 'No face picture? Use Lockdown mode' }).click();
  await expect.poll(() => events(page)).toEqual(['lockdown']);
  await openRefined(page, 'IntroduceYourselfSheet', 'lockdown');
  await listen(page);
  const sheet = page.getByRole('dialog', { name: 'Introduce yourself' });
  await expect(sheet.locator('input[type=file]')).toHaveCount(0);
  await sheet.getByRole('checkbox').check();
  await sheet.getByRole('button', { name: 'Send to Lena' }).click();
  await expect.poll(() => events(page)).toEqual(['submit::none']);
});

test('while the action runs nothing can be closed or sent twice', async ({ page }) => {
  await openRefined(page, 'IntroduceYourselfSheet', 'busy');
  const sheet = page.getByRole('dialog', { name: 'Introduce yourself' });
  await expect(sheet.getByRole('button', { name: 'Close' })).toBeDisabled();
  await expect(sheet.getByRole('button', { name: 'Send to Lena' })).toBeDisabled();
});
