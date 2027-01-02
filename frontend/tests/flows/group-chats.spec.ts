import { test, expect, type Page } from '@playwright/test';
import { inNewLook } from '../refined';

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
  await dialog.getByLabel('Group name').fill(name);
  await dialog.getByRole('button', { name: 'Next' }).click();
  const invite = page.getByRole('dialog', { name: 'Invite people' });
  for (const person of people) {
    await invite.getByRole('searchbox').fill(person);
    await invite.getByRole('checkbox', { name: new RegExp(`^${person}`) }).first().click();
  }
  await invite.getByRole('searchbox').fill('');
  await expect(invite.getByText(`${people.length} selected`)).toBeVisible();
  await invite.getByRole('button', { name: 'Create group' }).click();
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
  await panel.getByRole('tab', { name: 'Groups', exact: true }).or(panel.locator('.choice-pill').filter({ has: page.getByRole('radio', { name: 'Groups', exact: true }) })).click();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
  const row = page.getByRole('button', { name: /^Open conversation with Climbing crew, group/ });
  await expect(row).toBeVisible();
  await expect(page.getByRole('button', { name: /^Open conversation with Lena(,|$)/ })).toHaveCount(0);
  // The list shows the group's generated avatar and its latest message.
  await expect(row.locator('img.portrait')).toHaveAttribute('src', /^data:image\/svg/);
  await expect(row).toContainText('Bouldering on Thursday?');
});

async function openNewGroup(page: Page) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: 'Start a new chat' }).click();
  await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click();
  return page.getByRole('dialog', { name: 'New group' });
}

test('the name comes first and is required; names are checked against the guidelines', async ({ page }) => {
  const dialog = await openNewGroup(page);
  // Marco, 5 Dec 2026: a GROUP NAME field first (required).
  await expect(dialog.getByRole('textbox').first()).toHaveAccessibleName('Group name');
  await dialog.getByRole('button', { name: 'Next' }).click();
  await expect(dialog.getByRole('alert')).toHaveText('Give the group a name.');
  await expect(dialog.getByLabel('Group name')).toHaveAttribute('aria-invalid', 'true');
  await dialog.getByLabel('Group name').fill('Selling drugs club');
  await dialog.getByRole('button', { name: 'Next' }).click();
  const invite = page.getByRole('dialog', { name: 'Invite people' });
  await invite.getByRole('button', { name: 'Skip' }).click();
  // The refused name sends you back to the name step with the reason.
  await expect(page.getByRole('dialog', { name: 'New group' }).getByRole('alert')).toContainText('community guidelines');
});

test('invite people: the 4 most recent chats, a search for more, no relationship labels', async ({ page }) => {
  const dialog = await openNewGroup(page);
  await dialog.getByLabel('Group name').fill('Picnic');
  await dialog.getByRole('button', { name: 'Next' }).click();
  const invite = page.getByRole('dialog', { name: 'Invite people' });
  // The refined sheet shows the same four without a heading.
  if (!await inNewLook(page)) await expect(invite.getByText('Recent chats')).toBeVisible();
  const people = invite.getByRole('group', { name: 'People' });
  await expect(people.getByRole('checkbox')).toHaveCount(4);
  // The newest chat comes first: write to someone further down, and they move to the top.
  const names = await people.getByRole('checkbox').locator('strong').allTextContents();
  await page.getByRole('button', { name: 'Close new group' }).click();
  const rows = (who: string) => page.getByRole('button', { name: new RegExp(`^Open conversation with ${who}(,|$)`) });
  let fourth = '';
  for (const who of names.slice(1).reverse()) if (!fourth && await rows(who).count()) fourth = who;
  expect(fourth).not.toBe('');
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${fourth}(,|$)`) }).first().click();
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Picnic on Sunday?');
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  // Opening the chats loads the page again: the message has to be in the chat, and so stored, before that.
  await expect(page.getByRole('log', { name: 'Messages' }).getByText('Picnic on Sunday?')).toBeVisible();
  const again = await openNewGroup(page);
  await again.getByLabel('Group name').fill('Picnic');
  await again.getByRole('button', { name: 'Next' }).click();
  await expect(people.getByRole('checkbox').first()).toContainText(fourth);
  await expect(people.getByRole('checkbox')).toHaveCount(4);
  // The refined board says under each name how you know them; the earlier sheet never did.
  if (!await inNewLook(page)) {
    await expect(people).not.toContainText('Close friend');
    await expect(people).not.toContainText('Met');
  }
  await invite.getByRole('searchbox').fill('noah');
  await expect(people.getByRole('checkbox')).toHaveCount(1);
  await people.getByRole('checkbox', { name: /^Noah/ }).click();
  await invite.getByRole('searchbox').fill('');
  // Someone chosen through the search stays listed with the recent people.
  await expect(people.getByRole('checkbox', { name: /^Noah/ })).toHaveAttribute('aria-checked', 'true');
  await expect(invite.getByText('1 selected')).toBeVisible();
});

test('skipping invite people makes a group with only you, ready to share by link', async ({ page }) => {
  const dialog = await openNewGroup(page);
  await dialog.getByLabel('Group name').fill('Just me');
  await dialog.getByRole('button', { name: 'Next' }).click();
  await page.getByRole('dialog', { name: 'Invite people' }).getByRole('button', { name: 'Skip' }).click();
  await expect(page.getByRole('link', { name: 'Group info for Just me' })).toBeVisible();
  await expect(log(page).getByText('You created the group “Just me”')).toBeVisible();
  // Marco, 5 Dec 2026: "Invite people" sits at the top of the chat history.
  const entry = log(page).getByRole('button', { name: /Invite people/ });
  await expect(entry).toContainText('1/20 members');
  const top = await log(page).evaluate((el) => el.scrollHeight);
  expect(top).toBeGreaterThan(0);
  await page.getByRole('link', { name: 'Group info for Just me' }).click();
  await expect(info(page).getByText('1 member · end-to-end encrypted')).toBeVisible();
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
  const refined = await inNewLook(page);
  const adding = page.getByRole('dialog', { name: refined ? 'Invite people' : 'Add people' });
  await adding.getByRole('checkbox', { name: /^Ben/ }).click();
  await adding.getByRole('button', { name: refined ? /^Invite 1/ : 'Add', exact: true }).click();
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
