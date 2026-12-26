import { expect, test, type Browser, type Page } from '@playwright/test';
import { account, cliDevice, openAccount, opened, signUp, type Account } from './backend';
import { samplePdf } from '../../src/lib/components/ChatPdfViewer.preview';

// A PDF shared to two chats at once when the second one can't take it at first: nobody gets it twice.

const FILE = 'Workshop plan.pdf';
const received = (page: Page) => page.getByRole('log', { name: 'Messages' }).getByText(FILE, { exact: true });

async function connect(sender: Page, recipient: Page, a: Account, b: Account) {
  const sending = await openAccount(sender);
  await sending.getByText('Connections and sharing', { exact: true }).click();
  await sending.getByLabel('Find by username').fill(b.username);
  await sending.getByRole('button', { name: 'Find people' }).click();
  await sending.getByRole('button', { name: `Connect with ${b.username}` }).click();
  await expect(sender.getByText(`Connection request sent to ${b.username}.`)).toBeVisible();
  await sending.getByRole('button', { name: 'Close', exact: true }).click();
  const receiving = await openAccount(recipient);
  await receiving.getByText('Connections and sharing', { exact: true }).click();
  await receiving.getByRole('button', { name: `Accept ${a.username}` }).click();
  await expect(receiving.getByRole('button', { name: `Add ${a.username} to close friends` })).toBeVisible();
  await receiving.getByRole('button', { name: 'Close', exact: true }).click();
}

/** Requests of the sender's app about a single chat pass through here. */
type Gate = (chat: string, method: string) => 'pass' | 'refuse' | Promise<'pass' | 'refuse'>;

async function twoChats(page: Page, browser: Browser, gate: { current: Gate }) {
  await page.context().route(/\/chats\/[0-9a-f]{8}-[0-9a-f-]{27}/, async (route) => {
    const id = /\/chats\/([0-9a-f-]{36})/.exec(route.request().url())![1];
    if (await gate.current(id, route.request().method()) === 'pass') await route.continue();
    else await route.abort('connectionfailed');
  });
  const sender = account('sharer');
  const recipients = [account('shareone'), account('sharetwo')];
  await signUp(page, sender);
  const peers: Page[] = [];
  for (const user of recipients) {
    const peer = await (await browser.newContext()).newPage();
    await signUp(peer, user);
    peers.push(peer);
  }
  const devices: ReturnType<typeof cliDevice>[] = [];
  for (const user of [sender, ...recipients]) {
    const device = cliDevice();
    await device.login(user.email);
    device.run(['development-entitlement']);
    devices.push(device);
  }
  const ids = devices.slice(1).map((device) => device.run(['me']).id as string);
  for (const device of devices.slice(1)) device.run(['logout']);
  const chats: string[] = [];
  const create = async (index: number) => {
    await connect(page, peers[index], sender, recipients[index]);
    const chat = devices[0].run(['chat-create', ids[index]]);
    devices[0].run(['chat-send', chat.id, 'Ready to share files.']);
    chats.push(chat.id);
  };
  const row = (user: Account) => page.getByRole('button', { name: new RegExp(`^Open conversation with ${user.username}`) }).first();
  return { sender, recipients, peers, chats, create, row };
}

async function sharePdf(page: Page) {
  await expect.poll(() => page.evaluate(() => !!navigator.serviceWorker.controller)).toBe(true);
  await page.evaluate(({ pdf, name }) => {
    const form = document.createElement('form');
    Object.assign(form, { action: '/share-target', method: 'POST', enctype: 'multipart/form-data', hidden: true });
    const file = document.createElement('input');
    Object.assign(file, { type: 'file', name: 'files' });
    const transfer = new DataTransfer();
    transfer.items.add(new File([pdf], name, { type: 'application/pdf' }));
    file.files = transfer.files;
    form.append(file);
    document.body.append(form);
    form.requestSubmit();
  }, { pdf: samplePdf(), name: FILE });
  return page.getByRole('dialog', { name: 'Share to SocialHub' });
}

async function openChat(peer: Page, sender: Account) {
  await peer.goto('/#chats');
  await opened(peer);
  await peer.getByRole('button', { name: new RegExp(`^Open conversation with ${sender.username}`) }).first().click();
}

test('one of two chats fails: "Try again" sends only there, and each has the file once', async ({ page, browser }) => {
  test.setTimeout(240_000);
  const gate = { current: (() => 'pass') as Gate };
  const { sender, recipients, peers, chats, create, row } = await twoChats(page, browser, gate);
  await create(0);
  await create(1);
  await page.goto('/#chats');
  await opened(page);
  for (const user of recipients) await expect(row(user)).toBeVisible({ timeout: 30_000 });
  // Both chats are ready on this device: each can be opened and written in.
  for (const user of recipients) {
    await row(user).click();
    await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toBeEnabled({ timeout: 60_000 });
    await page.goto('/#chats');
  }
  const sheet = await sharePdf(page);
  for (const user of recipients) await sheet.getByRole('button', { name: `${user.username}, Chat` }).click({ timeout: 60_000 });
  let refused = 0;
  gate.current = (chat, method) => (chat === chats[1] && method === 'POST' ? (refused++, 'refuse') : 'pass');
  await sheet.getByRole('button', { name: 'Send to 2' }).click();
  await expect(sheet.getByRole('alert')).toContainText(recipients[1].username, { timeout: 90_000 });
  expect(refused).toBeGreaterThan(0);
  await openChat(peers[0], sender);
  await expect(received(peers[0])).toHaveCount(1, { timeout: 60_000 });

  const posts: string[] = [];
  gate.current = (chat, method) => { if (method === 'POST') posts.push(chat); return 'pass'; };
  await sheet.getByRole('button', { name: 'Try again' }).click();
  await expect(sheet).toBeHidden({ timeout: 60_000 });
  await openChat(peers[1], sender);
  await expect(received(peers[1])).toHaveCount(1, { timeout: 60_000 });
  await page.waitForTimeout(5_000);
  for (const peer of peers) await expect(received(peer)).toHaveCount(1);
  expect(posts).toContain(chats[1]);
});

test('a chat that turns out to wait for this device gets the file as soon as it is ready', async ({ page, browser }) => {
  test.setTimeout(240_000);
  const gate = { current: (() => 'pass') as Gate };
  const { sender, recipients, peers, chats, create, row } = await twoChats(page, browser, gate);
  await create(0);
  await page.goto('/#chats');
  await opened(page);
  await row(recipients[0]).click();
  await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toBeEnabled({ timeout: 60_000 });
  // From here on this device can't join the second chat, and learns so only after a while.
  let open = false;
  gate.current = async (chat) => {
    if (chat === chats[0] || open) return 'pass';
    await new Promise((resolve) => setTimeout(resolve, 3_000));
    return 'refuse';
  };
  await create(1);
  await page.goto('/#chats');
  await expect(row(recipients[1])).toBeVisible({ timeout: 60_000 });
  const sheet = await sharePdf(page);
  for (const user of recipients) await sheet.getByRole('button', { name: `${user.username}, Chat` }).click({ timeout: 60_000 });
  await sheet.getByRole('button', { name: 'Send to 2' }).click();
  await openChat(peers[0], sender);
  await expect(received(peers[0])).toHaveCount(1, { timeout: 60_000 });
  // Still under way, the chat still in the list, no error.
  await expect(sheet.getByRole('button', { name: `${recipients[1].username}, Chat` })).toBeVisible();
  await expect(sheet.getByRole('alert')).toHaveCount(0);
  open = true;
  await expect(sheet).toBeHidden({ timeout: 60_000 });
  await openChat(peers[1], sender);
  await expect(received(peers[1])).toHaveCount(1, { timeout: 60_000 });
  for (const peer of peers) await expect(received(peer)).toHaveCount(1);
});
