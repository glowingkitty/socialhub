/**
 * Blocking someone against the real server and the WASM core (docs/specs/message-requests.md
 * "Block"): Alice blocks Bob from the chat's info page. Bob isn't told and his message looks sent,
 * but it never reaches Alice, who can't write to him either. After "Unblock" in Settings his next
 * message arrives; the one from before stays hidden.
 */
import { expect, test, type Page } from '@playwright/test';
import { inNewLook } from '../refined';
import { openSettings } from '../settings';
import { account, entitle, openAccount, signUp, type Account } from './backend';
import { proofCaptions } from './proof';

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const field = (page: Page) => page.getByRole('textbox', { name: 'Message', exact: true });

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
async function sendText(page: Page, text: string) {
  await field(page).fill(text);
  await field(page).press('Enter');
}
async function openChat(page: Page, name: string) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) }).first().click();
  await log(page).waitFor();
}

test('block from a chat: messages stop without a word, Settings unblocks, later messages arrive', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const alice = account('blalice');
  const bob = account('blbob');
  const other = await browser.newContext();
  try {
    const bobPage = await other.newPage();
    await signUp(page, alice);
    await signUp(bobPage, bob);
    for (const a of [alice, bob]) await entitle(a);
    await connect(page, bobPage, alice, bob);

    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(bob.username) }).click();
    await log(page).waitFor();
    await sendText(page, 'Hello from Alice');
    await openChat(bobPage, alice.username);
    await expect(log(bobPage).getByText('Hello from Alice')).toBeVisible({ timeout: 30_000 });
    await sendText(bobPage, 'Before the block');
    await expect(log(page).getByText('Before the block')).toBeVisible({ timeout: 30_000 });

    // Alice blocks Bob; the server confirms it before the page says so.
    await page.getByRole('button', { name: 'Chat info' }).click();
    const blocking = page.waitForResponse((response) => new URL(response.url()).pathname.endsWith('/blocks') && response.request().method() === 'POST');
    await page.getByRole('button', { name: /^Block / }).click();
    const confirm = page.getByRole('dialog', { name: /^Block .*\?$/ });
    await expect(confirm).toContainText('They won’t be told.');
    await confirm.getByRole('button', { name: 'Block', exact: true }).click();
    expect((await blocking).ok()).toBe(true);
    await expect(page.getByRole('button', { name: /^Unblock / })).toBeVisible({ timeout: 30_000 });
    await page.getByRole('button', { name: /^Back to the chat/ }).click();
    await expect(page.getByTestId('chat-blocked')).toHaveCount(1);
    await expect(page.getByTestId('chat-blocked')).toBeVisible();
    await expect(field(page)).toHaveCount(0);
    captions.endStep('Alice blocks Bob in the chat’s info page; she can’t write to him any more.');

    // For Bob it looks sent, and nothing tells him about the block.
    await sendText(bobPage, 'During the block');
    const during = log(bobPage).locator('.message-row', { hasText: 'During the block' });
    await expect(during).toBeVisible();
    await expect(during).not.toContainText('Not sent');
    await expect(bobPage.getByText(/blocked/i)).toHaveCount(0);

    // Alice, after a fresh start that fetches everything, has no trace of it.
    await page.reload();
    await openChat(page, bob.username);
    await expect(log(page).getByText('Before the block')).toBeVisible({ timeout: 30_000 });
    // While the chat slides in, its previous pane can still be there for a moment.
    await expect(page.getByTestId('chat-blocked')).toHaveCount(1);
    await expect(page.getByTestId('chat-blocked')).toBeVisible();
    await expect(page.getByText('During the block')).toHaveCount(0);
    captions.endStep('Bob’s message looks sent to him and never reaches Alice.');

    // Settings → Privacy → Blocked people.
    const menu = await openSettings(page, 'Privacy and security');
    const refined = await inNewLook(page);
    if (refined) await menu.getByTestId('blocked-people-row').click();
    const blocked = refined ? page.getByRole('dialog', { name: 'Blocked people' }) : menu.getByRole('group', { name: 'Blocked people' });
    const unblocking = page.waitForResponse((response) => /\/blocks\/[^/]+$/.test(new URL(response.url()).pathname) && response.request().method() === 'DELETE');
    await blocked.getByRole('button', { name: /^Unblock / }).click();
    expect((await unblocking).ok()).toBe(true);
    await expect(blocked.getByText('No one is blocked.')).toBeVisible();

    // Bob's next message arrives; the one written during the block stays hidden.
    await sendText(bobPage, 'After the block');
    await page.reload();
    await openChat(page, bob.username);
    await expect(log(page).getByText('After the block')).toBeVisible({ timeout: 60_000 });
    await expect(page.getByText('During the block')).toHaveCount(0);
    await expect(page.getByTestId('chat-blocked')).toHaveCount(0);
    captions.endStep('Alice unblocks Bob in Settings: his next message arrives, the hidden one stays hidden.');
    await captions.save();
  } finally {
    await other.close();
  }
});
