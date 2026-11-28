import { expect, test, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { account, enrollAuthenticator, logIn, signUp, type Account } from './backend';

// Marco, 28 Nov: chat reminders on every device of an account. Manual reminders sync end-to-end
// encrypted (set, edit, delete); a reply on one device ends the wait and the manual reminder on
// all of them; the server only ever sees random ids and times. Real WASM core + server.

const SYNC = { timeout: 45_000 };
const row = (page: Page, name: string) => page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) });
const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });
const chip = (page: Page, name: string) =>
  page.locator('.chat-swipe-row, [data-chat-id]').filter({ has: row(page, name) }).locator('.row-reminder');

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  const open = async (page: Page) => {
    await page.getByRole('button', { name: 'Account (test build)' }).click();
    const sheet = page.getByRole('dialog', { name: 'Account' });
    await sheet.getByText('Connections and sharing', { exact: true }).click();
    return sheet;
  };
  const sending = await open(sender);
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  const receiving = await open(recipient);
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}

async function remind(page: Page, name: string, choice: string) {
  await page.goto('/#chats');
  await row(page, name).hover();
  await page.getByRole('button', { name: `More actions for ${name}` }).click();
  await page.getByRole('menuitem', { name: 'Remind…' }).click();
  await page.getByRole('dialog', { name: `Remind me about ${name}` }).getByRole('button', { name: choice }).click();
}

test('reminders sync across two devices; a reply on one ends the wait and the reminder everywhere', async ({ page: laptop, browser }) => {
  const a = account('remindme');
  const b = account('remindyou');
  const friendContext = await browser.newContext();
  const phoneContext = await browser.newContext();
  try {
    const friend = await friendContext.newPage();
    const phone = await phoneContext.newPage();
    await signUp(laptop, a);
    await signUp(friend, b);
    await connect(laptop, friend, a, b);
    await logIn(phone, a, await enrollAuthenticator(laptop));

    // The friend writes; the chat waits for a's reply on both of a's devices.
    await friend.goto('/#chats');
    await friend.getByRole('button', { name: 'Start a new chat' }).click();
    await friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) }).click();
    await messages(friend).waitFor();
    await friend.getByRole('textbox', { name: 'Message', exact: true }).fill('Lunch on Friday?');
    await friend.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(messages(friend).getByText('Lunch on Friday?')).toBeVisible();
    for (const device of [laptop, phone]) {
      await device.goto('/#chats');
      await expect(row(device, b.username)).toHaveAccessibleName(/waiting for your reply/, SYNC);
    }

    // Set on the phone (encrypted record + a random wake-up id on the server), seen on the laptop.
    const wake = phone.waitForRequest((req) => req.url().startsWith(`${API_URL}/reminder-wakes/`) && req.method() === 'PUT');
    await remind(phone, b.username, 'In 1 hour');
    const wakeRequest = await wake;
    expect(Object.keys(wakeRequest.postDataJSON())).toEqual(['due_at']);
    expect(wakeRequest.url()).not.toContain(b.username);
    await expect(chip(phone, b.username)).toBeVisible();
    await laptop.reload();
    await expect(chip(laptop, b.username)).toBeVisible(SYNC);
    const first = await chip(laptop, b.username).textContent();

    // Edited on the laptop: the phone shows the new time.
    await remind(laptop, b.username, 'Tomorrow morning');
    await expect(chip(laptop, b.username)).toContainText('Tomorrow 09:00');
    await phone.reload();
    await expect(chip(phone, b.username)).toContainText('Tomorrow 09:00', SYNC);
    expect(first).not.toContain('Tomorrow 09:00');

    // Deleted on the phone: gone on the laptop.
    await chip(phone, b.username).click();
    await phone.getByRole('dialog', { name: `Remind me about ${b.username}` }).getByRole('button', { name: 'Cancel reminder' }).click();
    await expect(chip(phone, b.username)).toHaveCount(0);
    await laptop.reload();
    await expect(row(laptop, b.username)).toBeVisible(SYNC);
    await expect(chip(laptop, b.username)).toHaveCount(0, SYNC);

    // Set again, then a's laptop replies: the wait and the reminder end on the phone too.
    await remind(phone, b.username, 'This evening');
    await laptop.reload();
    await expect(chip(laptop, b.username)).toBeVisible(SYNC);
    await row(laptop, b.username).click();
    await expect(messages(laptop).getByText('Lunch on Friday?')).toBeVisible(SYNC);
    await laptop.getByRole('textbox', { name: 'Message', exact: true }).fill('Friday works');
    await laptop.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(messages(laptop).getByText('Friday works')).toBeVisible();
    await phone.reload();
    await expect(row(phone, b.username)).toBeVisible(SYNC);
    await expect(row(phone, b.username)).not.toHaveAccessibleName(/waiting for your reply/, SYNC);
    await expect(chip(phone, b.username)).toHaveCount(0, SYNC);
    // And now the friend's side waits for a reply.
    await friend.goto('/#chats');
    await expect(row(friend, a.username)).toHaveAccessibleName(/waiting for your reply/, SYNC);
  } finally {
    await friendContext.close();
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
      await page.goto('/#chats');
      await page.reload();
      await page.getByRole('button', { name: 'Open settings' }).click();
      return page.getByRole('group', { name: 'Reply reminders' });
    };
    await expect((await settings(laptop)).getByLabel('Reply reminders')).toHaveValue('2880');
    const write = laptop.waitForRequest((req) => req.url() === `${API_URL}/reply-reminders` && req.method() === 'PUT');
    await (await settings(laptop)).getByLabel('Reply reminders').selectOption({ label: 'After 3 days' });
    expect((await write).postDataJSON()).toEqual({ delay_minutes: 4320 });
    await expect((await settings(phone)).getByLabel('Reply reminders')).toHaveValue('4320', SYNC);
    await (await settings(phone)).getByLabel('Reply reminders').selectOption({ label: 'Off' });
    await laptop.reload();
    await expect((await settings(laptop)).getByLabel('Reply reminders')).toHaveValue('off', SYNC);
  } finally {
    await phoneContext.close();
  }
});
