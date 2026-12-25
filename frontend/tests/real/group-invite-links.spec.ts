/**
 * Group invite links against the real server and the WASM core (docs/specs/group-invite-links.md):
 * Alice (admin) and Bob have a group; Alice makes an invite link. A guest opens it in a fresh
 * browser (name and terms in the join sheet) and an account (Carol, who knows nobody) opens it
 * too; Alice's device checks each request and adds them to the MLS group. Everyone reads new
 * messages end to end, nobody reads what came before they joined, the guest can't attach files,
 * and after Alice turns the link off a new browser is told it doesn't work. Every request is
 * recorded: the link's key, the group name, the names and the messages never reach the server.
 */
import { openInviteLink } from '../refined';
import { expect, test, type Page, type Request } from '@playwright/test';
import { settled } from '../settle';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { account, signUp, guestName, type Account, openAccount, entitle } from './backend';

const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });
const NAME = 'Rooftop garden crew';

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

function record(pages: Page[]) {
  const seen: { url: string; body: string }[] = [];
  const keep = (req: Request) => {
    if (req.url().startsWith(API_URL) || req.url().includes('/api/')) seen.push({ url: req.url(), body: req.postData() ?? '' });
  };
  for (const p of pages) p.on('request', keep);
  return seen;
}

async function send(page: Page, text: string) {
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(messages(page).getByText(text)).toBeVisible();
}

test('invite link: a guest and an account join end to end; text only for guests; turning it off', async ({ page, browser }, info) => {
  test.setTimeout(420_000);
  const captions = proofCaptions(info);
  const alice = account('lalice');
  const bob = account('lbob');
  const carol = account('lcarol');
  const anna = guestName('Anna');
  const contexts = await Promise.all([browser.newContext(), browser.newContext(), browser.newContext(), browser.newContext()]);
  try {
    const [bobPage, guestPage, carolPage, latePage] = await Promise.all(contexts.map((c) => c.newPage()));
    await signUp(page, alice);
    await signUp(bobPage, bob);
    await signUp(carolPage, carol);
    for (const a of [alice, bob]) {
      await entitle(a);
    }
    await connect(page, bobPage, alice, bob);
    const wire = record([page, bobPage, guestPage, carolPage, latePage]);

    // Alice makes the group with Bob and writes before anyone joins by link.
    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click();
    const dialog = page.getByRole('dialog', { name: 'New group' });
    await dialog.getByLabel('Group name').fill(NAME);
    await dialog.getByRole('button', { name: 'Next' }).click();
    const invite = page.getByRole('dialog', { name: 'Invite people' });
    await invite.getByRole('searchbox').fill(bob.username);
    await invite.getByRole('checkbox', { name: new RegExp(bob.username) }).click();
    await invite.getByRole('button', { name: 'Create group' }).click();
    await expect(page.getByRole('link', { name: `Group info for ${NAME}` })).toBeVisible({ timeout: 60_000 });
    await send(page, 'Before the link: seedlings on Saturday.');
    captions.endStep('Alice creates the group with Bob and writes the first message.');

    // "Invite people" at the top of the chat: the link with its QR code; approval is the default.
    await messages(page).getByRole('button', { name: /Invite people/ }).click();
    await openInviteLink(page);
    const view = page.getByRole('dialog', { name: 'Invite people' });
    const who = view.getByRole('combobox', { name: 'Who can join' });
    const urlText = view.getByTestId('group-invite-url');
    await expect(urlText).toHaveAttribute('data-url', /\/g\/[A-Za-z0-9_-]{43}#k=[A-Za-z0-9_-]{43}$/, { timeout: 30_000 });
    await expect(view.getByRole('img', { name: `QR code to join ${NAME}` })).toBeVisible();
    // Links default to 30 days (d96a98a1, owner 6 Dec 2026).
    await expect(view.getByText(/Expires in (29|30) days/)).toBeVisible();
    await expect(who).toHaveValue('1');
    const link = new URL((await urlText.getAttribute('data-url'))!);
    const secret = new URLSearchParams(link.hash.slice(1)).get('k')!;
    await page.screenshot({ path: info.outputPath('invite-link.png'), scale: 'css' });
    await view.getByRole('button', { name: 'Close invite people' }).click();
    captions.endStep('Alice opens Invite people at the top of the chat: a link with a QR code, approval on.');

    // The guest: a fresh browser, name and terms in the join sheet over the blurred chat.
    await guestPage.goto(link.pathname + link.hash);
    await expect(guestPage).not.toHaveURL(/#k=/);
    const sheet = guestPage.getByRole('dialog', { name: NAME });
    await expect(sheet).toBeVisible({ timeout: 30_000 });
    await expect(sheet.getByText(/2 members · end-to-end encrypted/)).toBeVisible();
    await sheet.getByLabel('Your name').fill(anna);
    await sheet.getByRole('checkbox', { name: /I’m 16 or older and accept the Terms of Use/ }).check();
    await guestPage.screenshot({ path: info.outputPath('join-sheet-guest.png'), scale: 'css' });
    await expect(sheet.getByText('An admin approves each person who joins.')).toBeVisible();
    await sheet.getByRole('button', { name: 'Join group' }).click();
    await expect(sheet.getByRole('status')).toContainText('Waiting for an admin to accept you', { timeout: 60_000 });
    // Alice sees the request in the chat (the name arrives end-to-end encrypted) and accepts.
    const asking = messages(page).getByRole('list', { name: 'Asking to join' });
    await expect(asking.getByText(`${anna} wants to join via invite link`)).toBeVisible({ timeout: 60_000 });
    await page.screenshot({ path: info.outputPath('join-request.png'), scale: 'css' });
    await asking.getByRole('button', { name: `Accept ${anna}` }).click();
    await expect(sheet).toHaveCount(0, { timeout: 90_000 });
    await expect(guestPage.getByRole('link', { name: `Group info for ${NAME}` })).toBeVisible({ timeout: 60_000 });
    // No history from before joining.
    await expect(messages(guestPage).getByText('Before the link: seedlings on Saturday.')).toHaveCount(0);
    // Guests: text only; File explains why and offers a free account (since e21260ae).
    await expect(guestPage.locator('#composer-attach-hint')).toHaveText('Sign up to send voice messages and files');
    await guestPage.locator(".composer-action-toggle").click();
    await guestPage.getByRole('button', { name: 'Add attachment', exact: true }).click();
    const accountSheet = guestPage.getByRole('dialog', { name: 'SocialHub account' });
    await expect(accountSheet.getByText('Sign up to send voice messages and files')).toBeVisible();
    await accountSheet.getByRole('button', { name: 'Close', exact: true }).click();
    await expect(accountSheet).toHaveCount(0);
    await send(guestPage, 'Hi all, I can water on Sundays.');
    captions.endStep('A guest opens the link, gives a name, accepts the terms and joins without an account.');

    // Members see who joined and read the guest's message.
    await expect(messages(page).getByText(`${anna} joined via invite link`)).toBeVisible({ timeout: 60_000 });
    await expect(messages(page).getByText('Hi all, I can water on Sundays.')).toBeVisible({ timeout: 30_000 });

    // "Anyone with the link can join": Carol (an account, connected to nobody here) just taps
    // Join, and a member's device adds her without a request.
    await messages(page).getByRole('button', { name: /Invite people/ }).click();
    await openInviteLink(page);
    await who.selectOption({ label: 'Anyone with the link can join' });
    await expect(who).toHaveValue('0', { timeout: 30_000 });
    await view.getByRole('button', { name: 'Close invite people' }).click();
    await carolPage.goto(link.pathname + link.hash);
    const carolSheet = carolPage.getByRole('dialog', { name: NAME });
    await expect(carolSheet).toBeVisible({ timeout: 30_000 });
    await expect(carolSheet.getByLabel('Your name')).toHaveCount(0);
    await carolSheet.getByRole('button', { name: 'Join group' }).click();
    await expect(carolSheet).toHaveCount(0, { timeout: 90_000 });
    await expect(carolPage.getByRole('link', { name: `Group info for ${NAME}` })).toBeVisible({ timeout: 60_000 });
    await carolPage.locator(".composer-action-toggle").click();
    await expect(carolPage.getByRole('button', { name: 'Add attachment', exact: true })).not.toHaveAttribute('aria-disabled', 'true');
    // Close the actions again: they replace the message field while open.
    await carolPage.locator(".composer-action-toggle").click();
    await expect(carolPage.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible();
    captions.endStep('With "Anyone with the link can join", Carol, signed in, joins with one tap.');

    // Everyone reads new messages, end to end.
    await send(page, 'Welcome both! Tools are in the shed.');
    for (const p of [bobPage, guestPage, carolPage]) {
      if (p !== guestPage && p !== carolPage) {
        await p.goto('/#chats');
        await p.getByRole('button', { name: `Open conversation with ${NAME}, group` }).first().click();
      }
      await expect(messages(p).getByText('Welcome both! Tools are in the shed.')).toBeVisible({ timeout: 60_000 });
    }
    await expect(messages(bobPage).getByText(`${anna} joined via invite link`)).toBeVisible();
    await send(carolPage, 'Thanks, see you Saturday.');
    await expect(messages(guestPage).getByText('Thanks, see you Saturday.')).toBeVisible({ timeout: 60_000 });
    await expect(messages(page).getByText('Thanks, see you Saturday.')).toBeVisible({ timeout: 60_000 });
    await settled(guestPage);
    await guestPage.screenshot({ path: info.outputPath('guest-in-group.png'), scale: 'css' });
    captions.endStep('Four people in the group read each other end to end.');

    // Turning the link off: it stops at once.
    await page.getByRole('link', { name: `Group info for ${NAME}` }).click();
    await page.getByRole('dialog', { name: 'Group info' }).getByRole('button', { name: /Invite via link/ }).click();
    const linkView = page.getByRole('dialog', { name: 'Invite via link' });
    await expect(linkView.getByText(/2 people joined/)).toBeVisible({ timeout: 30_000 });
    await linkView.getByRole('button', { name: 'Turn off link' }).click();
    await linkView.getByRole('group', { name: 'Turn off the link' }).getByRole('button', { name: 'Turn off link' }).click();
    await expect(linkView.getByRole('button', { name: 'Make invite link' })).toBeVisible();
    await latePage.goto(link.pathname + link.hash);
    await expect(latePage.getByRole('alert')).toContainText('This invite link doesn’t work anymore', { timeout: 30_000 });
    captions.endStep('Alice turns the link off; a new browser opening it is told it no longer works.');

    // The server never saw the link's key, the group name, the names or the messages.
    for (const { url, body } of wire) {
      const whole = url + '\n' + body;
      expect(whole.includes(secret), `the link key reached ${url}`).toBe(false);
      if (url.includes('/chats/group-name/check')) continue;
      for (const text of [NAME, anna, 'Before the link', 'I can water on Sundays', 'Tools are in the shed', 'see you Saturday']) {
        expect(body.includes(text), `${text} sent in plaintext to ${url}`).toBe(false);
      }
    }
    await captions.save();
  } finally {
    await Promise.all(contexts.map((c) => c.close()));
  }
});
