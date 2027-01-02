import { expect, test } from '@playwright/test';
import { mockPlaces } from '../contact-helpers';
import { account, addContact, expectContact, logIn, signUp } from './backend';

/** With the new plans on (VITE_SOCIALHUB_GUEST_PLUS=1 for the build and the server). */
test('without Plus one device goes on, and the paused one keeps everything', { tag: '@phone' }, async ({ browser }, info) => {
  test.skip(process.env.VITE_SOCIALHUB_GUEST_PLUS !== '1', 'needs the new plans');
  test.setTimeout(420_000);
  const device = async () => {
    const page = await (await browser.newContext()).newPage();
    await mockPlaces(page);
    return page;
  };
  // The run's one free first month goes to somebody else, so this account has no plan.
  const other = await device();
  await signUp(other, account('gift'));
  await other.context().close();

  const a = account('onedevice');
  const one = await device();
  await signUp(one, a);
  await addContact(one, { name: 'Ana Duarte' });
  const two = await device();
  await logIn(two, a);
  const choose = two.locator('dialog.plus-ended');
  await expect(choose).toHaveAccessibleName('Guests use one device', { timeout: 30_000 });
  await expect(choose.getByRole('listitem')).toHaveCount(2);
  await two.screenshot({ path: info.outputPath('1-choose.png') });

  // What the first browser holds: its databases and its stored keys.
  const held = () => one.evaluate(async () => ({
    databases: (await indexedDB.databases()).map(({ name }) => name).sort(),
    keys: Object.keys(localStorage).sort(),
  }));
  const before = await held();
  expect(before.databases.length).toBeGreaterThan(0);

  await choose.getByRole('button', { name: /This device/ }).click();
  await choose.getByRole('button', { name: 'Go on as a guest' }).click();
  await expect(choose).toHaveCount(0);

  const paused = (page: typeof one) => page.getByRole('heading', { name: 'You’re using SocialHub on another device' });
  await expect(paused(one)).toBeVisible({ timeout: 90_000 });
  const after = await held();
  for (const name of before.databases) expect(after.databases).toContain(name);
  for (const key of before.keys) expect(after.keys).toContain(key);
  // Still paused after a restart, never the log-in page.
  await one.reload();
  await expect(one.getByText(/isn’t saved in this browser/)).toHaveCount(0);
  await expect(paused(one)).toBeVisible({ timeout: 5_000 });
  await one.waitForTimeout(3_000); // nothing else shows once the app has started
  await expect(one.getByText(/isn’t saved in this browser/)).toHaveCount(0);
  await expect(one.locator('main')).toHaveCount(1);
  await one.screenshot({ path: info.outputPath('2-paused.png') });

  // The paused one may still ask for the chats it missed; the device in use approves.
  await one.getByRole('button', { name: 'Get my newer chats here first' }).click();
  await one.getByRole('button', { name: /From another device/ }).click();
  await expect(one.getByRole('heading', { name: 'Approve on your other device' })).toBeVisible();
  await one.screenshot({ path: info.outputPath('3-ask-for-chats.png') });
  await one.getByRole('button', { name: 'Cancel' }).click();

  // Chosen instead: it goes on without logging in, with everything; now the other one is paused.
  await one.getByRole('button', { name: 'Use this device instead' }).click();
  await expect(one.locator('html')).toHaveAttribute('data-signed-in', a.username, { timeout: 60_000 });
  await expect(paused(one)).toHaveCount(0);
  await one.goto('/#people');
  await expectContact(one, 'Ana Duarte');
  await expect(paused(two)).toBeVisible({ timeout: 90_000 });
});
