/**
 * Stickers against the real server and the WASM core (Marco, 29 Nov 2026: stickers were broken
 * in chats with accounts). The sticker's id travels inside the encrypted message; sender and
 * recipient both show it as a sticker, in a one-to-one chat and in a group.
 */
import { expect, test, type Page } from '@playwright/test';
import { account, cliDevice, openAccount, signedIn, signUp, type Account } from './backend';

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  const sending = await openAccount(sender);
  await sending.getByText('Connections and sharing', { exact: true }).click();
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  // Wait for the request: its result removes the button, which moves Close up.
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  const receiving = await openAccount(recipient);
  await receiving.getByText('Connections and sharing', { exact: true }).click();
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}
const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
async function pickSticker(page: Page, label: string) {
  await page.getByRole('button', { name: 'Show emoji and stickers' }).click();
  await page.getByRole('tab', { name: /Stickers/ }).click();
  const wire = page.waitForRequest((req) => req.url().includes('/messages') && req.method() === 'POST' && req.postData()?.includes('"application"') === true);
  await page.getByRole('button', { name: `Send sticker: ${label}` }).click();
  expect((await wire).postData()).not.toContain(label);
  await expect(log(page).getByRole('img', { name: `Sticker: ${label}` }).last()).toBeVisible({ timeout: 30_000 });
}

test('stickers reach the recipient as stickers, one-to-one and in a group', async ({ page, browser }) => {
  test.setTimeout(240_000);
  const a = account('stka');
  const b = account('stkb');
  const other = await browser.newContext();
  try {
    const bobPage = await other.newPage();
    await signUp(page, a);
    await signUp(bobPage, b);
    for (const x of [a, b]) { const cli = cliDevice(); await cli.login(x.email); cli.run(['development-entitlement']); }
    await connect(page, bobPage, a, b);

    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(b.username) }).click();
    await log(page).waitFor();
    await pickSticker(page, 'Hi!');
    await bobPage.goto('/#chats');
    await bobPage.getByRole('button', { name: new RegExp(`^Open conversation with ${a.username}`) }).first().click();
    await expect(log(bobPage).getByRole('img', { name: 'Sticker: Hi!' })).toBeVisible({ timeout: 30_000 });

    await page.goto('/#chats');
    // Cached rows show before the core has reopened the account (39745d41), and the app remounts
    // once it has: wait for the account before opening the chooser.
    await signedIn(page, a);
    await expect(page.getByRole('button', { name: new RegExp(`^Open conversation with ${b.username}`) }).first()).toBeVisible({ timeout: 30_000 });
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click();
    const dialog = page.getByRole('dialog', { name: 'New group' });
    await dialog.getByLabel('Group name').fill('Sticker club');
    await dialog.getByRole('button', { name: 'Next' }).click();
    const invite = page.getByRole('dialog', { name: 'Invite people' });
    await invite.getByRole('searchbox').fill(b.username);
    await invite.getByRole('checkbox', { name: new RegExp(b.username) }).click();
    await invite.getByRole('button', { name: 'Create group' }).click();
    await expect(page.getByRole('link', { name: 'Group info for Sticker club' })).toBeVisible({ timeout: 60_000 });
    await bobPage.goto('/#chats');
    await bobPage.getByRole('button', { name: /^Open conversation with Sticker club, group/ }).first().click({ timeout: 30_000 });
    await log(bobPage).waitFor();
    await pickSticker(bobPage, 'Thank you!');
    await expect(log(page).getByRole('img', { name: 'Sticker: Thank you!' })).toBeVisible({ timeout: 30_000 });
  } finally {
    await other.close();
  }
});
