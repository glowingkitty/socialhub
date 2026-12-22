/**
 * Profiles from a group chat against the real server and the WASM core (Marco, 6 Dec 2026;
 * docs/specs/group-chats.md "Profiles from a group"). Alice has a group with an open invite link;
 * a guest (Anna) and an account Alice has never met (Carol) join and write. Alice taps each name:
 * Anna's profile is the guest card ("Guest", a placeholder picture) and Message opens a one-to-one
 * chat with her (the shared group vouches for it) which Anna reads end to end; Carol's is her public
 * profile (no private details). Report sends a profile report.
 */
import { expect, test, type Page } from '@playwright/test';
import { account, cliDevice, signUp, guestName } from './backend';

const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });
const NAME = 'Board games night';

async function send(page: Page, text: string) {
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(messages(page).getByText(text)).toBeVisible();
}

async function join(page: Page, link: URL, name?: string) {
  await page.goto(link.pathname + link.hash);
  const sheet = page.getByRole('dialog', { name: NAME });
  await expect(sheet).toBeVisible({ timeout: 30_000 });
  if (name) {
    await sheet.getByLabel('Your name').fill(name);
    await sheet.getByRole('checkbox', { name: /I’m 16 or older and accept the Terms of Use/ }).check();
  }
  await sheet.getByRole('button', { name: 'Join group' }).click();
  await expect(sheet).toHaveCount(0, { timeout: 90_000 });
  await expect(page.getByRole('link', { name: `Group info for ${NAME}` })).toBeVisible({ timeout: 60_000 });
}

test('a group member’s name opens their profile: guest card and one-to-one chat, public profile, report', async ({ page, browser }) => {
  test.setTimeout(420_000);
  const alice = account('palice');
  const carol = account('pcarol');
  const anna = guestName('Anna');
  const contexts = await Promise.all([browser.newContext(), browser.newContext()]);
  try {
    const [guestPage, carolPage] = await Promise.all(contexts.map((c) => c.newPage()));
    await signUp(page, alice);
    await signUp(carolPage, carol);
    const cli = cliDevice();
    await cli.login(alice.email);
    cli.run(['development-entitlement']);

    // A group with only Alice, and an open link.
    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click();
    await page.getByRole('dialog', { name: 'New group' }).getByLabel('Group name').fill(NAME);
    await page.getByRole('dialog', { name: 'New group' }).getByRole('button', { name: 'Next' }).click();
    await page.getByRole('dialog', { name: 'Invite people' }).getByRole('button', { name: 'Skip' }).click();
    await expect(page.getByRole('link', { name: `Group info for ${NAME}` })).toBeVisible({ timeout: 60_000 });
    await messages(page).getByRole('button', { name: /Invite people/ }).click();
    const view = page.getByRole('dialog', { name: 'Invite people' });
    // The link is the QR code's data-url; who can join is a menu (group-invite-links.spec.ts).
    const who = view.getByRole('combobox', { name: 'Who can join' });
    await expect(view.getByTestId('group-invite-url')).toHaveAttribute('data-url', /\/g\//, { timeout: 30_000 });
    await who.selectOption({ label: 'Anyone with the link can join' });
    await expect(who).toHaveValue('0', { timeout: 30_000 });
    const link = new URL((await view.getByTestId('group-invite-url').getAttribute('data-url'))!);
    await view.getByRole('button', { name: 'Close invite people' }).click();

    await join(guestPage, link, anna);
    await send(guestPage, 'Hi from Anna');
    await join(carolPage, link);
    await send(carolPage, 'Hi from Carol');
    await expect(messages(page).getByText('Hi from Anna')).toBeVisible({ timeout: 60_000 });
    await expect(messages(page).getByText('Hi from Carol')).toBeVisible({ timeout: 60_000 });

    // Carol (an account Alice hasn't met): her public profile, no "Guest", Block and Report.
    await messages(page).getByRole('button', { name: new RegExp(`^Open @?${carol.username}’s profile$`) }).first().click();
    await expect(page.getByRole('heading', { level: 1, name: new RegExp(carol.username) })).toBeVisible({ timeout: 30_000 });
    await expect(page.locator('[data-profile-tag]')).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Block', exact: true })).toHaveCount(0);
    await page.getByRole('tab', { name: 'About me', exact: true }).click();
    await expect(page.getByRole('button', { name: 'Block', exact: true })).toBeVisible();
    await page.getByRole('button', { name: 'Report', exact: true }).click();
    const report = page.getByRole('dialog', { name: 'Report profile' });
    await report.getByRole('radio', { name: 'Harassment or bullying' }).check();
    await report.getByRole('button', { name: 'Send report' }).click();
    await expect(page.getByText('Thanks for reporting. A person will look at it.')).toBeVisible({ timeout: 30_000 });

    // Anna (a guest): the guest card; Message opens a one-to-one chat she reads end to end.
    await page.goto('/#chats');
    await page.getByRole('button', { name: new RegExp(`^Open conversation with ${NAME}, group`) }).first().click();
    await messages(page).getByRole('button', { name: new RegExp(`^Open @?${anna}’s profile$`) }).first().click();
    await expect(page.getByRole('heading', { level: 1, name: anna })).toBeVisible({ timeout: 30_000 });
    await expect(page.locator('[data-profile-tag]')).toHaveText('Guest');
    await expect(page.locator('[data-guest-card]')).toContainText('joined without an account');
    await page.getByRole('button', { name: 'Message', exact: true }).click();
    await send(page, 'Hi Anna, just you and me');
    await guestPage.goto('/#chats');
    await guestPage.getByRole('button', { name: /^Open conversation with / }).filter({ hasNotText: NAME }).first().click({ timeout: 60_000 });
    await expect(messages(guestPage).getByText('Hi Anna, just you and me')).toBeVisible({ timeout: 60_000 });
  } finally {
    await Promise.all(contexts.map((c) => c.close()));
  }
});
