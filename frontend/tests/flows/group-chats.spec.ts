import { test, expect, type Page } from '@playwright/test';

// Marco, 28 Nov 2026 (docs/specs/group-chats.md): "New group" lives in the existing plus /
// "Start a conversation" chooser; group info manages members, admins, name, photo, mute and
// leaving; every change is a line in the chat; groups work with the Chats filters.
// This is the demo (browser-local); the real backend has tests/real/group-chats.spec.ts.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const info = (page: Page) => page.getByRole('dialog', { name: 'Group info' });

async function createGroup(page: Page, name: string, people: string[]) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: 'Start a new chat' }).click();
  await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click();
  const dialog = page.getByRole('dialog', { name: 'New group' });
  await expect(dialog.getByRole('button', { name: 'Next' })).toBeDisabled();
  for (const person of people) await dialog.getByRole('checkbox', { name: new RegExp(`^${person}`) }).click();
  await expect(dialog.getByText(`${people.length} selected`)).toBeVisible();
  await dialog.getByRole('button', { name: 'Next' }).click();
  const details = page.getByRole('dialog', { name: 'Name your group' });
  await details.getByLabel('Group name').fill(name);
  await details.getByRole('button', { name: 'Create group' }).click();
  await expect(page.getByRole('link', { name: `Group info for ${name}` })).toBeVisible();
}

test('create a group from the chooser, chat, and find it with the Groups filter', async ({ page }) => {
  await createGroup(page, 'Climbing crew', ['Lena', 'Noah']);
  await expect(log(page).getByText('You created the group “Climbing crew”')).toBeVisible();
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Bouldering on Thursday?');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(log(page).getByText('Bouldering on Thursday?')).toBeVisible();

  await page.goto('/#chats');
  await page.getByRole('button', { name: 'Search and filter', exact: true }).click();
  const panel = page.getByRole('dialog', { name: 'Filter chats', exact: true });
  await panel.getByRole('tab', { name: 'Groups', exact: true }).click();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
  const row = page.getByRole('button', { name: /^Open conversation with Climbing crew, group/ });
  await expect(row).toBeVisible();
  await expect(page.getByRole('button', { name: /^Open conversation with Lena(,|$)/ })).toHaveCount(0);
  // The list shows the group's generated avatar and its latest message.
  await expect(row.locator('img.portrait')).toHaveAttribute('src', /^data:image\/svg/);
  await expect(row).toContainText('Bouldering on Thursday?');
});

test('names are checked; an empty selection cannot continue', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: 'Start a new chat' }).click();
  await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click();
  const dialog = page.getByRole('dialog', { name: 'New group' });
  await dialog.getByRole('searchbox', { name: 'Search your people' }).fill('noah');
  await expect(dialog.getByRole('checkbox')).toHaveCount(1);
  await dialog.getByRole('checkbox', { name: /^Noah/ }).click();
  await dialog.getByRole('button', { name: 'Next' }).click();
  const details = page.getByRole('dialog', { name: 'Name your group' });
  await details.getByLabel('Group name').fill('Selling drugs club');
  await details.getByRole('button', { name: 'Create group' }).click();
  await expect(details.getByRole('alert')).toContainText('community guidelines');
});

test('group info: rename, add, make admin, remove and leave, each with a line in the chat', async ({ page }) => {
  await createGroup(page, 'Supper club', ['Lena', 'Noah']);
  await page.getByRole('link', { name: 'Group info for Supper club' }).click();
  await expect(info(page).getByText('3 members · end-to-end encrypted')).toBeVisible();
  await expect(info(page).getByText('Creator · admin')).toBeVisible();

  await info(page).getByRole('button', { name: 'Rename' }).click();
  await info(page).getByLabel('Group name').fill('Supper club 🍝');
  await info(page).getByRole('button', { name: 'Save' }).click();
  await expect(info(page).getByRole('heading', { name: 'Supper club 🍝' })).toBeVisible();

  await info(page).getByRole('button', { name: 'Add people' }).click();
  const adding = page.getByRole('dialog', { name: 'Add people' });
  await adding.getByRole('checkbox', { name: /^Ben/ }).click();
  await adding.getByRole('button', { name: 'Add', exact: true }).click();
  await expect(info(page).getByText('4 members · end-to-end encrypted')).toBeVisible();

  await info(page).getByRole('button', { name: 'Options for Lena' }).click();
  await info(page).getByRole('button', { name: 'Make admin' }).click();
  await expect(info(page).getByRole('listitem').filter({ hasText: 'Lena' }).getByText('Admin')).toBeVisible();

  await info(page).getByRole('button', { name: 'Options for Noah' }).click();
  await info(page).getByRole('button', { name: 'Remove from group' }).click();
  await expect(info(page).getByText('3 members · end-to-end encrypted')).toBeVisible();
  await info(page).getByRole('button', { name: 'Close group info' }).click();

  for (const line of ['You renamed the group to “Supper club 🍝”', 'You added Ben', 'You made Lena an admin', 'You removed Noah'])
    await expect(log(page).getByText(line)).toBeVisible();

  // Mute from the info screen uses the chat's mute choices.
  await page.getByRole('link', { name: 'Group info for Supper club 🍝' }).click();
  await info(page).getByRole('button', { name: 'Mute notifications' }).click();
  await page.getByRole('dialog', { name: 'Mute notifications' }).getByRole('button', { name: 'Always' }).click();
  await expect(info(page).getByRole('button', { name: 'Unmute' })).toBeVisible();
  await page.goto('/#chats');
  await expect(page.getByRole('button', { name: /^Open conversation with Supper club 🍝, group.*muted/ })).toBeVisible();
  await page.getByRole('button', { name: /^Open conversation with Supper club 🍝, group/ }).click();
  await page.getByRole('link', { name: 'Group info for Supper club 🍝' }).click();
  await info(page).getByRole('button', { name: 'Leave group' }).click();
  await page.getByRole('dialog', { name: 'Leave group?' }).getByRole('button', { name: 'Leave group' }).click();
  await expect(page.getByText('You left “Supper club 🍝”')).toBeVisible();
  await page.goto('/#chats');
  await expect(page.getByRole('button', { name: /^Open conversation with Supper club/ })).toHaveCount(0);
});

test('the creator always stays an admin', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Friday Makers, group/ }).click();
  await page.getByRole('link', { name: 'Group info for Friday Makers' }).click();
  // In the demo you're an admin of Friday Makers; Marco created it and stays an admin.
  await info(page).getByRole('button', { name: 'Options for Marco' }).click();
  await expect(info(page).getByText('The creator stays an admin.')).toBeVisible();
  await expect(info(page).getByRole('button', { name: 'Remove from group' })).toHaveCount(0);
});

test('a group with one other person is not their one-to-one chat', async ({ page }) => {
  await createGroup(page, 'Just us two', ['Lena']);
  await page.goto('/#chats');
  await page.getByRole('button', { name: 'Start a new chat' }).click();
  await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /^Lena/ }).click();
  // The one-to-one chat with Lena opens, not the group.
  await expect(page.getByRole('link', { name: 'Group info for Just us two' })).toHaveCount(0);
  await expect(page.locator('section[aria-label="Conversation with Lena"]').first()).toBeVisible();
});
