import { expect, test, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { inNewLook } from '../refined';
import { openSettings } from '../settings';
import { acceptProfileSheet, account, enrollAuthenticator, guestName, logIn, opened, showToCamera, signUp, signedIn, type Account } from './backend';

// Marco, 28 Nov: chat reminders on every device of an account. Manual reminders sync end-to-end
// encrypted (set, edit, delete); a reply on one device ends the wait and the manual reminder on
// all of them; the server only ever sees random ids and times. Real WASM core + server.

const SYNC = { timeout: 45_000 };
const row = (page: Page, name: string) => page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) });
const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });
const chip = (page: Page, name: string) =>
  page.locator('.chat-swipe-row, [data-chat-id]').filter({ has: row(page, name) }).locator('.row-reminder');

/**
 * The friend (a guest) scans the account's connection QR and the account accepts. (Finding
 * people by username needs a paid, validated profile; the QR works for everyone.)
 */
async function connectByQr(account: Page, friend: Page, friendName: string) {
  await account.getByRole('button', { name: 'Share your profile' }).first().click();
  const qr = account.getByRole('img', { name: 'Your SocialHub connection QR code' });
  await expect(qr).toBeVisible({ timeout: 30_000 });
  const png = Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');
  await friend.goto('/#people');
  await opened(friend);
  await showToCamera(friend, png);
  await friend.getByRole('button', { name: 'Add contact', exact: true }).click();

  await acceptProfileSheet(friend, friendName);
  await friend.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click();
  await showToCamera(friend, null);
  await account.goto('/#people');
}

/** A fresh load of the chat list, once the core has reopened the account. */
async function fresh(page: Page, a: Account) {
  await page.goto('/#chats');
  await page.reload();
  await opened(page);
  await signedIn(page, a);
}

async function remind(page: Page, name: string, choice: string) {
  await row(page, name).hover();
  await page.getByRole('button', { name: `More actions for ${name}` }).click();
  await page.getByRole('menuitem', { name: 'Remind…' }).click();
  await page.getByRole('dialog', { name: `Remind me about ${name}` }).getByRole('button', { name: choice }).click();
}

test('reminders sync across two devices; a reply on one ends the wait and the reminder everywhere', async ({ page: laptop, browser }) => {
  test.setTimeout(240_000);
  const a = account('remindme');
  const friendName = guestName('fren');
  const phoneContext = await browser.newContext();
  const friend = await browser.newPage();
  try {
    const phone = await phoneContext.newPage();
    await signUp(laptop, a);
    const secret = await enrollAuthenticator(laptop);
    await connectByQr(laptop, friend, friendName);
    await logIn(phone, a, secret);

    // The friend writes; the chat waits for a's reply on both of a's devices.
    await friend.goto('/#chats');
    await friend.getByRole('button', { name: 'Start a new chat' }).click();
    await friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) }).click({ timeout: 30_000 });
    await messages(friend).waitFor();
    await friend.getByRole('textbox', { name: 'Message', exact: true }).fill('Lunch on Friday?');
    await friend.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(messages(friend).getByText('Lunch on Friday?')).toBeVisible();
    for (const device of [laptop, phone]) {
      await fresh(device, a);
      await expect(row(device, friendName)).toHaveAccessibleName(/waiting for your reply/, SYNC);
    }

    // Set on the phone (encrypted record + a random wake-up id on the server), seen on the laptop.
    const wake = phone.waitForRequest((req) => req.url().startsWith(`${API_URL}/reminder-wakes/`) && req.method() === 'PUT');
    await fresh(phone, a);
    await remind(phone, friendName, 'In 1 hour');
    const wakeRequest = await wake;
    expect(Object.keys(wakeRequest.postDataJSON())).toEqual(['due_at']);
    expect(wakeRequest.url()).not.toContain(friendName);
    await expect(chip(phone, friendName)).toBeVisible();
    await fresh(laptop, a);
    await expect(chip(laptop, friendName)).toBeVisible(SYNC);
    const first = await chip(laptop, friendName).textContent();

    // Edited on the laptop: the phone shows the new time.
    await fresh(laptop, a);
    await remind(laptop, friendName, 'Tomorrow morning');
    await expect(chip(laptop, friendName)).toContainText('Tomorrow 09:00');
    await fresh(phone, a);
    await expect(chip(phone, friendName)).toContainText('Tomorrow 09:00', SYNC);
    expect(first).not.toContain('Tomorrow 09:00');

    // Deleted on the phone: gone on the laptop.
    await chip(phone, friendName).click();
    await phone.getByRole('dialog', { name: `Remind me about ${friendName}` }).getByRole('button', { name: 'Cancel reminder' }).click();
    await expect(chip(phone, friendName)).toHaveCount(0);
    await fresh(laptop, a);
    await expect(row(laptop, friendName)).toBeVisible(SYNC);
    await expect(chip(laptop, friendName)).toHaveCount(0, SYNC);

    // Set again, then a's laptop replies: the wait and the reminder end on the phone too.
    await fresh(phone, a);
    await remind(phone, friendName, 'This evening');
    await fresh(laptop, a);
    await expect(chip(laptop, friendName)).toBeVisible(SYNC);
    await row(laptop, friendName).click();
    await expect(messages(laptop).getByText('Lunch on Friday?')).toBeVisible(SYNC);
    await laptop.getByRole('textbox', { name: 'Message', exact: true }).fill('Friday works');
    await laptop.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(messages(laptop).getByText('Friday works')).toBeVisible();
    await fresh(phone, a);
    await expect(row(phone, friendName)).toBeVisible(SYNC);
    await expect(row(phone, friendName)).not.toHaveAccessibleName(/waiting for your reply/, SYNC);
    await expect(chip(phone, friendName)).toHaveCount(0, SYNC);
    // And now the friend's side waits for a reply.
    await friend.goto('/#chats');
    await expect(row(friend, a.username)).toHaveAccessibleName(/waiting for your reply/, SYNC);
  } finally {
    await friend.close();
    await phoneContext.close();
  }
});

test('reply reminder delay is an account setting: changed on one device, shown on the other', async ({ page: laptop, browser }) => {
  const a = account('delays');
  const phoneContext = await browser.newContext();
  try {
    const phone = await phoneContext.newPage();
    await signUp(laptop, a);
    await logIn(phone, a, await enrollAuthenticator(laptop));
    const settings = async (page: Page) => {
      // A fresh load reads the account's setting from the server.
      await fresh(page, a);
      const menu = await openSettings(page, 'Notifications and reminders');
      return await inNewLook(page) ? menu : page.getByRole('group', { name: 'Reply reminders' });
    };
    // A select; in the refined settings a row that opens the choices in a sheet.
    const expectDelay = async (page: Page, value: string, label: string) => {
      const group = await settings(page);
      if (await inNewLook(page)) await expect(group.getByTestId('reply-reminders')).toContainText(label, SYNC);
      else await expect(group.getByLabel('Reply reminders')).toHaveValue(value, SYNC);
    };
    const choose = async (page: Page, label: string) => {
      const group = await settings(page);
      if (!await inNewLook(page)) return void await group.getByLabel('Reply reminders').selectOption({ label });
      await group.getByTestId('reply-reminders').click();
      await page.getByRole('dialog', { name: 'Reply reminders' }).getByRole('radio', { name: label, exact: true }).click();
    };
    await expectDelay(laptop, '2880', 'After 2 days');
    const write = laptop.waitForRequest((req) => req.url() === `${API_URL}/reply-reminders` && req.method() === 'PUT');
    await choose(laptop, 'After 3 days');
    expect((await write).postDataJSON()).toEqual({ delay_minutes: 4320 });
    await expectDelay(phone, '4320', 'After 3 days');
    const off = phone.waitForResponse((res) => res.url() === `${API_URL}/reply-reminders` && res.request().method() === 'PUT');
    await choose(phone, 'Off');
    expect((await off).ok()).toBe(true);
    await expectDelay(laptop, 'off', 'Off');
  } finally {
    await phoneContext.close();
  }
});

// Marco, 5 Dec: a deleted chat came back with "Chat with … is waiting for your reply". Deleting
// now removes it on every device of the account, with its reminders, until the other person
// writes again; then it comes back fresh, with only the new message.
test('a deleted chat stays gone on both devices, without reminders, until the friend writes again', async ({ page: laptop, browser }) => {
  test.setTimeout(240_000);
  const a = account('deletes');
  const friendName = guestName('gone');
  const phoneContext = await browser.newContext();
  const friend = await browser.newPage();
  try {
    const phone = await phoneContext.newPage();
    await signUp(laptop, a);
    const secret = await enrollAuthenticator(laptop);
    await connectByQr(laptop, friend, friendName);
    await logIn(phone, a, secret);

    await friend.goto('/#chats');
    await friend.getByRole('button', { name: 'Start a new chat' }).click();
    await friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) }).click({ timeout: 30_000 });
    await messages(friend).waitFor();
    const send = async (text: string) => {
      await friend.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
      await friend.getByRole('button', { name: 'Send', exact: true }).click();
      await expect(messages(friend).getByText(text)).toBeVisible();
    };
    await send('Lunch on Friday?');
    await fresh(phone, a);
    await expect(row(phone, friendName)).toHaveAccessibleName(/waiting for your reply/, SYNC);
    await remind(phone, friendName, 'In 1 hour');
    await expect(chip(phone, friendName)).toBeVisible();

    // Deleted on the phone: one request naming only the chat's random id.
    const deletion = phone.waitForRequest((req) => req.url().endsWith('/deletion') && req.method() === 'PUT');
    await row(phone, friendName).hover();
    await phone.getByRole('button', { name: `More actions for ${friendName}` }).click();
    await phone.getByRole('menuitem', { name: 'Delete' }).click();
    const dialog = phone.getByRole('dialog', { name: `Delete chat with ${friendName}?` });
    await expect(dialog).toContainText('removed from all your devices');
    await dialog.getByRole('button', { name: 'Delete', exact: true }).click();
    expect((await deletion).url()).not.toContain(friendName);
    await expect(row(phone, friendName)).toHaveCount(0);

    // Gone after a reload on both devices, with no reminder left in the synced record.
    for (const device of [phone, laptop]) {
      await fresh(device, a);
      await device.waitForTimeout(3000);
      await expect(row(device, friendName)).toHaveCount(0);
      await expect(device.locator('.row-reminder')).toHaveCount(0);
    }

    // The friend writes again: back on both devices, fresh, waiting for the new message only.
    await send('Still up for lunch?');
    for (const device of [laptop, phone]) {
      await fresh(device, a);
      await expect(row(device, friendName)).toHaveAccessibleName(/waiting for your reply/, SYNC);
      await expect(chip(device, friendName)).toHaveCount(0);
      await row(device, friendName).click();
      await expect(messages(device).getByText('Still up for lunch?')).toBeVisible(SYNC);
      await expect(messages(device).getByText('Lunch on Friday?')).toHaveCount(0);
    }
  } finally {
    await friend.close();
    await phoneContext.close();
  }
});
