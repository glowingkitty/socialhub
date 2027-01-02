import { expect, test } from '@playwright/test';
import { meetThree } from './meet';

/** With the new plans on (VITE_SOCIALHUB_GUEST_PLUS=1 for the build and the server, whose guests start groups of three). */
test('a guest starts a small group, and one person more shows the free way and Plus', { tag: '@phone' }, async ({ page, browser }, info) => {
  test.skip(process.env.VITE_SOCIALHUB_GUEST_PLUS !== '1', 'needs the new plans');
  test.setTimeout(600_000);
  const offer = await meetThree(page, browser);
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
});
