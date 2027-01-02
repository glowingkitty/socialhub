import { expect, test } from '@playwright/test';
import { meetThree } from './meet';

/** With the new plans on (VITE_SOCIALHUB_GUEST_PLUS=1 for the build and the server, whose guests start groups of three). */
test('a guest starts a small group and sends a small file; past each limit the free way and Plus show', { tag: '@phone' }, async ({ page, browser }, info) => {
  test.skip(process.env.VITE_SOCIALHUB_GUEST_PLUS !== '1', 'needs the new plans');
  test.setTimeout(600_000);
  const offer = await meetThree(page, browser);
  // What the page says goes into the test's output (synthetic data only).
  const started = Date.now();
  const say = (text: string) => console.log(`[page ${((Date.now() - started) / 1000).toFixed(1)}s] ${text.slice(0, 300)}`);
  page.on('console', (message) => say(`${message.type()}: ${message.text()}`));
  page.on('pageerror', (error) => say(`error: ${error.message}`));
  page.on('load', () => say('loaded'));
  page.on('requestfinished', (request) => { if (/\/media|\/messages|\/me\/limits/.test(request.url())) say(`${request.method()} ${new URL(request.url()).pathname.replace(/[0-9a-f-]{20,}/g, '…')}`); });
  let asked = 0;
  page.on('request', (request) => { if (request.url().endsWith('/me/limits')) asked++; });
  page.on('response', (response) => { if (response.status() >= 400) say(`${response.status()} ${new URL(response.url()).pathname.replace(/[0-9a-f-]{20,}/g, '…')}`); });
  await offer.getByRole('button', { name: 'Not now' }).click();

  await page.goto('/#chats');
  await page.getByRole('button', { name: 'Start a new chat' }).click();
  const chooser = page.getByRole('dialog', { name: 'Say hello to someone' });
  await chooser.getByRole('button', { name: /New group/ }).click();
  const details = page.getByRole('dialog', { name: 'New group' });
  await details.getByLabel('Group name').fill('Supper club');
  await expect(details.getByText('Add a photo')).toHaveCount(0); // guests can't send files yet
  await details.getByRole('button', { name: 'Next' }).click();

  const invite = page.getByRole('dialog', { name: 'Invite people' });
  await expect(invite.getByText(/Up to 3 people/)).toBeVisible();
  for (const name of ['Lena', 'Ravi', 'Elif']) {
    await invite.getByRole('searchbox').fill(name);
    await invite.getByRole('checkbox', { name: new RegExp(name) }).click();
  }
  const limit = page.locator('dialog.limit-sheet');
  await expect(limit.getByText('Guests start groups with up to 3 people.')).toBeVisible();
  await page.screenshot({ path: info.outputPath('1-limit.png') });
  await limit.getByRole('button', { name: /Start with 3/ }).click();
  await expect(limit).toHaveCount(0);
  await invite.getByRole('searchbox').fill('');
  await expect(invite.getByRole('checkbox', { checked: true })).toHaveCount(2);
  await invite.getByRole('button', { name: 'Create group' }).click();
  await expect(page.getByRole('link', { name: 'Group info for Supper club' })).toBeVisible({ timeout: 60_000 });
  await expect(page.getByRole('log', { name: 'Messages' }).getByText('You created the group “Supper club”')).toBeVisible();
  await expect(page.getByText('Group is full (3/3)')).toBeVisible();
  await page.screenshot({ path: info.outputPath('2-group.png') });

  // Files: a small one goes, a big one asks first and can stay here.
  const attach = (name: string, size: number) => page.locator('.composer input[type="file"], input[type="file"]').first().setInputFiles({ name, mimeType: 'application/zip', buffer: Buffer.alloc(size, 7) });
  const send = page.getByRole('button', { name: 'Send', exact: true });
  await attach('recipes.zip', 200_000);
  await send.click();
  const log = page.getByRole('log', { name: 'Messages' });
  await expect(log.getByText('recipes.zip')).toBeVisible();
  await expect(send).toHaveCount(0);
  await expect(page.locator('.cf-upload')).toHaveCount(0, { timeout: 60_000 });
  await expect(log.getByText('Not sent')).toHaveCount(0);
  await attach('all-recipes.zip', 3 * 1024 * 1024);
  await send.click();
  await expect(limit).toHaveAccessibleName('This file is too big');
  await expect(limit.getByText('It has 3 MB. Guests send up to 1 MB.')).toBeVisible();
  await page.screenshot({ path: info.outputPath('3-file.png') });
  await limit.getByRole('button', { name: 'Don’t send it' }).click();
  await expect(limit).toHaveCount(0);
  await expect(log.getByText('all-recipes.zip')).toHaveCount(0);
  await expect(log.getByText('Not sent')).toHaveCount(0);
  // The small one is on the server, not only in this browser.
  await page.reload();
  await expect(log.getByText('recipes.zip')).toBeVisible({ timeout: 60_000 });
  // Reloading in the middle of an upload still opens the chats.
  await attach('more.zip', 900_000);
  await send.click();
  await expect(log.getByText('more.zip')).toBeVisible();
  await page.reload();
  await expect(log.getByText('recipes.zip')).toBeVisible({ timeout: 90_000 });
  // The limits are asked for now and then, never in a loop.
  expect(asked).toBeLessThan(40);
});
