/**
 * Disappearing messages for whole chats against the real server and the WASM core
 * (docs/specs/disappearing-messages.md): Alice sets 30 seconds from the top of the chat, both see
 * the encrypted system line and the setting, a message sent afterwards shows its timer and
 * vanishes on both devices when its time is up, the message from before stays, and the server
 * copy is gone (in the isolated E2B stack, checked in its database).
 */
import { expect, test, type Page } from '@playwright/test';
import { inNewLook } from '../refined';
import { execFileSync } from 'node:child_process';
import { proofCaptions } from './proof';
import { account, openAccount, signUp, type Account, entitle } from './backend';

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });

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
  const field = page.getByRole('textbox', { name: 'Message', exact: true });
  await field.fill(text);
  await field.press('Enter');
}

/** Rows of 30-second messages the server still keeps (E2B stack only). */
function serverTimed(): number | undefined {
  if (process.env.SOCIALHUB_E2B_CALL_BUDGET !== '1') return undefined;
  const out = execFileSync('psql', ['-h', '127.0.0.1', '-p', '5457', '-U', 'socialhub', '-d', 'socialhub',
    '-v', 'ON_ERROR_STOP=1', '-tA', '-c',
    "SELECT count(*) FROM chat_messages WHERE kind='application' AND expires_at - created_at = interval '30 seconds'"],
  { env: { ...process.env, PGPASSWORD: 'development-only-socialhub' }, stdio: 'pipe' });
  return Number(out.toString().trim());
}

test('a 30 s timer: system line on both, a new message vanishes on both, the server copy goes', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const alice = account('dmalice');
  const bob = account('dmbob');
  const other = await browser.newContext();
  try {
    const bobPage = await other.newPage();
    await signUp(page, alice);
    await signUp(bobPage, bob);
    for (const a of [alice, bob]) {
      await entitle(a);
    }
    await connect(page, bobPage, alice, bob);

    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(bob.username) }).click();
    await log(page).waitFor();
    await sendText(page, 'Before the timer');
    await expect(log(page).getByText('Before the timer')).toBeVisible({ timeout: 30_000 });

    await bobPage.goto('/#chats');
    await bobPage.getByRole('button', { name: new RegExp(`^Open conversation with ${alice.username}`) }).first().click();
    await expect(log(bobPage).getByText('Before the timer')).toBeVisible({ timeout: 30_000 });
    const bobTop = log(bobPage).getByTestId('disappearing-top');
    // The refined start names the timer only while one is set; the setting is behind "…".
    const refined = await inNewLook(page);
    if (refined) await expect(bobTop).toHaveCount(0);
    else await expect(bobTop).toContainText('Off');

    // Alice sets 30 seconds, from the line at the top of the chat or from chat info.
    const top = log(page).getByTestId('disappearing-top');
    if (refined) {
      await expect(top).toHaveCount(0);
      await page.getByRole('button', { name: 'Chat info' }).click();
    } else {
      await expect(top).toContainText('Off');
      await top.click();
    }
    await page.getByTestId('chat-disappearing').click();
    const picker = page.getByRole('dialog', { name: 'Disappearing messages' });
    await picker.getByRole('radio', { name: '30 seconds', exact: true }).click();
    await expect(picker).toHaveCount(0);
    await page.getByRole('button', { name: /^Back to the chat/ }).click();
    await expect(log(page).getByText('You set disappearing messages to 30 seconds')).toBeVisible({ timeout: 30_000 });
    await expect(top).toContainText('30 seconds');
    // Bob (one-to-one: both may change it) gets the line and the setting.
    await expect(log(bobPage).getByText(/ set disappearing messages to 30 seconds/)).toBeVisible({ timeout: 30_000 });
    await expect(bobTop).toContainText('30 seconds', { timeout: 30_000 });
    captions.endStep('Alice sets disappearing messages to 30 seconds; both see the line and the setting.');

    await sendText(page, 'Gone in thirty');
    const mine = log(page).locator('.message-row', { hasText: 'Gone in thirty' });
    const theirs = log(bobPage).locator('.message-row', { hasText: 'Gone in thirty' });
    await expect(mine.getByTestId('message-timer')).toHaveAttribute('aria-label', /^Disappears in \d+ s$/, { timeout: 30_000 });
    await expect(theirs.getByTestId('message-timer')).toHaveAttribute('aria-label', /^Disappears in \d+ s$/, { timeout: 30_000 });
    const kept = serverTimed();
    if (kept !== undefined) expect(kept).toBeGreaterThanOrEqual(1);
    captions.endStep('A message sent now shows its timer on both devices.');

    // Its time is up: gone on both, with no tombstone; the message from before stays.
    await expect(mine).toHaveCount(0, { timeout: 60_000 });
    await expect(theirs).toHaveCount(0, { timeout: 60_000 });
    await expect(log(page).getByText('Before the timer')).toBeVisible();
    await expect(log(bobPage).getByText('Before the timer')).toBeVisible();
    await expect(log(bobPage).getByText('This message was deleted')).toHaveCount(0);
    // A reload keeps it gone (the core pruned the stored history).
    await bobPage.reload();
    // On a phone the chat itself reopens and covers the list.
    if (bobPage.viewportSize()!.width >= 720) await bobPage.getByRole('button', { name: new RegExp(`^Open conversation with ${alice.username}`) }).first().click();
    await expect(log(bobPage).getByText('Before the timer')).toBeVisible({ timeout: 30_000 });
    await expect(log(bobPage).getByText('Gone in thirty')).toHaveCount(0);
    // The server copy: the maintenance worker (every 5 s) deletes the expired row.
    if (kept !== undefined) await expect.poll(serverTimed, { timeout: 30_000 }).toBe(0);
    captions.endStep('Thirty seconds later the message is gone on both devices and on the server.');
    await captions.save();
  } finally {
    await other.close();
  }
});
