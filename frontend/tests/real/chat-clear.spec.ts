import { expect, test, type Page } from '@playwright/test';
import { account, acceptProfileSheet, enrollAuthenticator, guestName, logIn, opened, showToCamera, signUp, signedIn, type Account } from './backend';

// Marco, 6 Dec 2026 (docs/specs/chat-clear.md): "Clear chat" clears for everyone in the chat,
// on all their devices, as an end-to-end encrypted clear line. A device that was offline drops
// its copy when it comes back; messages after the clear stay; nothing comes back on a reload.
// Real WASM core + server.

const SYNC = { timeout: 45_000 };
const row = (page: Page, name: string) => page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) });
const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });
const clearLine = (page: Page) => messages(page).locator('.system-line[data-system="cleared"]');

async function connectByQr(account: Page, friend: Page, friendName: string) {
  await account.getByRole('button', { name: 'Share your profile' }).first().click();
  const qr = account.getByRole('img', { name: 'Your SocialHub connection QR code' });
  await expect(qr).toBeVisible({ timeout: 30_000 });
  const png = Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');
  await friend.goto('/#people');
  await opened(friend);
  await showToCamera(friend, png);
  await friend.getByRole('button', { name: 'Add contact', exact: true }).click();
  await friend.getByRole('menuitem', { name: 'Add contact', exact: true }).click();
  await acceptProfileSheet(friend, friendName);
  await friend.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click();
  await showToCamera(friend, null);
  await account.goto('/#people');
}
async function fresh(page: Page, a: Account) {
  await page.goto('/#chats');
  await page.reload();
  await opened(page);
  await signedIn(page, a);
}
async function send(page: Page, text: string) {
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(messages(page).getByText(text)).toBeVisible(SYNC);
}

test('clear chat removes the messages for everyone, also on a device that was offline', async ({ page: laptop, browser }) => {
  test.setTimeout(300_000);
  const a = account('clears');
  const friendName = guestName('clear');
  const phoneContext = await browser.newContext();
  const friend = await browser.newPage();
  try {
    let phone = await phoneContext.newPage();
    await signUp(laptop, a);
    const secret = await enrollAuthenticator(laptop);
    await connectByQr(laptop, friend, friendName);
    await logIn(phone, a, secret);

    await friend.goto('/#chats');
    await friend.getByRole('button', { name: 'Start a new chat' }).click();
    await friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) }).click({ timeout: 30_000 });
    await messages(friend).waitFor();
    await send(friend, 'Lunch on Friday?');
    await fresh(laptop, a);
    await row(laptop, friendName).click({ timeout: 45_000 });
    await expect(messages(laptop).getByText('Lunch on Friday?')).toBeVisible(SYNC);
    await send(laptop, 'Yes, at noon');
    // The phone has read both, then goes offline.
    await fresh(phone, a);
    await row(phone, friendName).click({ timeout: 45_000 });
    await expect(messages(phone).getByText('Yes, at noon')).toBeVisible(SYNC);
    await phone.close();

    // The laptop clears the chat for everyone, after a confirmation.
    await laptop.getByRole('button', { name: 'Chat info' }).click();
    await laptop.getByRole('region', { name: /^Chat info for / }).waitFor();
    await laptop.getByRole('button', { name: 'Clear chat' }).click();
    const dialog = laptop.getByRole('dialog', { name: 'Clear chat' });
    await expect(dialog).toContainText('Clear this chat for everyone? Messages will be deleted on all devices of everyone in this chat.');
    await dialog.getByRole('button', { name: 'Clear for everyone' }).click();
    await expect(clearLine(laptop)).toContainText(/You cleared the chat/, SYNC);
    await expect(messages(laptop).getByText('Lunch on Friday?')).toHaveCount(0);

    // The friend's copy goes too, with the line naming who cleared it; what they write next stays.
    await expect(clearLine(friend)).toContainText(/cleared the chat/, SYNC);
    await expect(messages(friend).getByText('Lunch on Friday?')).toHaveCount(0, SYNC);
    await expect(messages(friend).getByText('Yes, at noon')).toHaveCount(0);
    await send(friend, 'See you then');

    // The phone comes back online: its old copy is gone, the new message is there.
    phone = await phoneContext.newPage();
    await fresh(phone, a);
    await row(phone, friendName).click({ timeout: 45_000 });
    await expect(messages(phone).getByText('See you then')).toBeVisible(SYNC);
    await expect(clearLine(phone)).toBeVisible();
    await expect(messages(phone).getByText('Lunch on Friday?')).toHaveCount(0);
    await expect(messages(phone).getByText('Yes, at noon')).toHaveCount(0);

    // Nothing comes back on a reload, on any device.
    for (const device of [laptop, phone]) {
      await fresh(device, a);
      await row(device, friendName).click({ timeout: 45_000 });
      await expect(messages(device).getByText('See you then')).toBeVisible(SYNC);
      await expect(messages(device).getByText('Lunch on Friday?')).toHaveCount(0);
    }
    await friend.reload();
    await opened(friend);
    await friend.goto('/#chats');
    await friend.getByRole('button', { name: new RegExp(`^Open conversation with`) }).first().click({ timeout: 45_000 });
    await expect(messages(friend).getByText('See you then')).toBeVisible(SYNC);
    await expect(messages(friend).getByText('Lunch on Friday?')).toHaveCount(0);
  } finally {
    await friend.close();
    await phoneContext.close();
  }
});
