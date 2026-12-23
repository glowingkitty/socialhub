/**
 * Rough last seen against the real server and the WASM core (docs/specs/last-seen.md; Rust
 * crates/socialhub-server/tests/last_seen.rs): two accounts met in person (QR) see "Active today"
 * under each other's name in their one-to-one chat; nothing readable reaches the server; turning
 * it off hides it at once on both sides (mutual).
 */
import { expect, test, type Page, type Request } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { closeSettings, openSettings } from '../settings';
import { account, cliDevice, signUp, type Account } from './backend';

const LONG = { timeout: 60_000 };
const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });
const lastSeen = (page: Page) => page.locator('.chat-header').last().getByTestId('chat-last-seen');

/**
 * Met in person: `b` scans `a`'s in-person connection code and `a` accepts, through the CLI on
 * each account (the same code path as the app's QR scan; server test last_seen.rs `connect`).
 */
async function connectInPerson(a: Account, b: Account) {
  const [cliA, cliB] = [cliDevice(), cliDevice()];
  await cliA.login(a.email);
  await cliB.login(b.email);
  const link = cliA.text(['connection-code', '--once']).split('\n').find((line) => line.includes('/connect#'))!;
  const token = new URLSearchParams(link.split('#')[1]).get('c')!;
  const request = cliB.run(['scan-connection-code', token]);
  cliA.run(['accept', request.id]);
}

async function openChat(page: Page, name: string) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) }).first().click(LONG);
  await messages(page).waitFor();
}

test('people met in person see a rough last seen; sealed on the server; off hides it for both', async ({ page, browser }) => {
  test.setTimeout(300_000);
  const a: Account = account('seena');
  const b: Account = account('seenb');
  const other = await browser.newContext({ permissions: ['camera'] });
  const friend = await other.newPage();
  const bodies: string[] = [];
  const keep = (request: Request) => {
    if (request.url().startsWith(API_URL) || request.url().includes('/api/')) bodies.push(request.postData() ?? '');
  };
  page.on('request', keep);
  friend.on('request', keep);
  try {
    await signUp(page, a);
    await signUp(friend, b);
    await connectInPerson(a, b);

    // Bob starts the chat; both see "Active today" under the other's name.
    // The new connection reaches Bob's list on his next refresh: reopen until Alice is in it.
    await friend.reload();
    await page.reload();
    await expect(async () => {
      await friend.goto('/#chats');
      await friend.keyboard.press('Escape');
      await friend.getByRole('button', { name: 'Start a new chat' }).click();
      await friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) }).click({ timeout: 15_000 });
    }).toPass({ timeout: 180_000 });
    await messages(friend).waitFor();
    await friend.getByRole('textbox', { name: 'Message', exact: true }).fill('Met you at the meetup!');
    await friend.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(messages(friend).getByText('Met you at the meetup!')).toBeVisible(LONG);
    await openChat(page, b.username);
    await expect(lastSeen(page)).toHaveText('Active today', LONG);
    await expect.poll(async () => {
      await openChat(friend, a.username);
      return lastSeen(friend).textContent().catch(() => null);
    }, LONG).toBe('Active today');
    // Never a time on screen, and nothing readable in any request.
    await expect(lastSeen(page)).not.toHaveText(/\d/);
    for (const body of bodies) {
      expect(body).not.toContain('"active"');
      expect(body).not.toContain('"last_seen"');
    }

    // Alice turns it off: she sees nobody's at once, and Bob no longer sees hers.
    const menu = await openSettings(page, 'Privacy');
    const toggle = menu.getByTestId('last-seen-setting');
    await expect(toggle).toBeChecked(LONG);
    await toggle.click();
    await expect(toggle).not.toBeChecked();
    await expect(menu.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible(LONG);
    await closeSettings(page);
    await openChat(page, b.username);
    await expect(lastSeen(page)).toHaveCount(0);
    await expect.poll(async () => {
      await friend.reload();
      await openChat(friend, a.username);
      return lastSeen(friend).count();
    }, LONG).toBe(0);
  } finally {
    await other.close();
  }
});
