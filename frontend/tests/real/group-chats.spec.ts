/**
 * Group chats against the real server and the WASM core (docs/specs/group-chats.md): three
 * browsers create a group, chat, rename it, apply the admin rules, remove a member (who can no
 * longer read anything new) and leave. Every request is recorded: the group name and the
 * messages never travel in plaintext, except the name's one guidelines check.
 */
import { expect, test, type Page, type Request } from '@playwright/test';
import { settled } from '../settle';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { account, signUp, type Account, openAccount, entitle } from './backend';

const messages = (page: Page) => page.getByRole('log', { name: 'Messages' });
const NAME = 'Supper club Kreuzberg';
const RENAMED = 'Supper club Neukölln';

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

/** Every API request body (and URL) the pages send, to look for plaintext. */
function record(pages: Page[]) {
  const seen: { url: string; body: string }[] = [];
  const keep = (req: Request) => {
    if (req.url().startsWith(API_URL) || req.url().includes('/api/')) seen.push({ url: req.url(), body: req.postData() ?? '' });
  };
  for (const p of pages) p.on('request', keep);
  return seen;
}

async function openGroup(page: Page, name: string | RegExp) {
  await page.goto('/#chats');
  await page.getByRole('button', { name: typeof name === 'string' ? `Open conversation with ${name}, group` : name }).first().click();
  await messages(page).waitFor();
}
async function send(page: Page, text: string) {
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
  await expect(messages(page).getByText(text)).toBeVisible();
}

/** In-app banners (a connection accepted moments earlier, "You can chat now"; new group messages)
 * stack over the chat header for 5 s each; dismiss the whole stack before clicking the header. */
async function clearBanners(page: Page) {
  const close = page.locator('.notification-stack .notification-close');
  await expect.poll(async () => {
    if ((await close.count()) > 0) await close.first().click({ timeout: 2000 }).catch(() => {});
    return close.count();
  }, { timeout: 30_000, intervals: [100, 250, 500] }).toBe(0);
}

test('three browsers: create a group, chat, rename, admin rules, remove with a key update, leave', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const alice = account('galice');
  const bob = account('gbob');
  const carol = account('gcarol');
  const bobContext = await browser.newContext();
  const carolContext = await browser.newContext();
  try {
    const bobPage = await bobContext.newPage();
    const carolPage = await carolContext.newPage();
    await signUp(page, alice);
    await signUp(bobPage, bob);
    await signUp(carolPage, carol);
    // Finding people by username needs a paid plan on both sides (`/people` lists only paid,
    // validated accounts): the three test accounts get the development entitlement.
    for (const a of [alice, bob, carol]) {
      await entitle(a);
    }
    // Bob and Carol only know Alice; the group works anyway (Alice vouches for both).
    await connect(page, bobPage, alice, bob);
    await connect(page, carolPage, alice, carol);
    const wire = record([page, bobPage, carolPage]);
    captions.endStep('Three accounts; Alice has met Bob and Carol.');

    // "Connection accepted" can lie over the chat's header: close it, as a person would.
    await page.addLocatorHandler(page.locator('html:not(:has(dialog[open])) .notification-banner'), () => page.locator('.notification-close').first().click());

    // Create: the plus opens the chooser; "New group" is its first entry.
    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /New group/ }).click();
    // The name first (Marco, 5 Dec 2026), then Invite people.
    const dialog = page.getByRole('dialog', { name: 'New group' });
    await dialog.getByLabel('Group name').fill('kill yourself club');
    await dialog.getByRole('button', { name: 'Next' }).click();
    const invite = page.getByRole('dialog', { name: 'Invite people' });
    for (const who of [bob.username, carol.username]) {
      await invite.getByRole('searchbox').fill(who);
      await invite.getByRole('checkbox', { name: new RegExp(who) }).click();
    }
    await invite.getByRole('searchbox').fill('');
    await expect(invite.getByText('2 selected')).toBeVisible();
    await invite.getByRole('button', { name: 'Create group' }).click();
    // The refused name goes back to the name step with the reason; the people stay chosen.
    await expect(dialog.getByRole('alert')).toContainText('breaks the community guidelines', { timeout: 30_000 });
    await dialog.getByLabel('Group name').fill(NAME);
    await dialog.getByRole('button', { name: 'Next' }).click();
    await expect(invite.getByText('2 selected')).toBeVisible();
    await invite.getByRole('button', { name: 'Create group' }).click();
    await expect(page.getByRole('link', { name: `Group info for ${NAME}` })).toBeVisible({ timeout: 60_000 });
    await expect(messages(page).getByText(`You created the group “${NAME}”`)).toBeVisible();
    await send(page, 'First course at eight.');
    captions.endStep('Alice creates the group with a checked name and says hello.');

    await openGroup(bobPage, NAME);
    await expect(messages(bobPage).getByText('First course at eight.')).toBeVisible();
    await send(bobPage, 'Bringing bread.');
    await carolPage.goto('/#chats');
    // Unanswered highlight: others wrote, Carol hasn't.
    await expect(carolPage.getByRole('button', { name: new RegExp(`Open conversation with ${NAME}, group.*waiting for your reply`) })).toBeVisible();
    // The Groups filter shows it.
    await carolPage.getByRole('button', { name: 'Search and filter' }).click();
    const filters = carolPage.getByRole('dialog', { name: 'Filter chats', exact: true });
    await filters.getByRole('tab', { name: 'Groups' }).or(filters.locator('.choice-pill').filter({ hasText: 'Groups' })).click();
    await filters.getByRole('button', { name: 'Show results' }).click();
    await expect(carolPage.getByRole('button', { name: new RegExp(`Open conversation with ${NAME}, group`) })).toBeVisible();
    await openGroup(carolPage, new RegExp(`Open conversation with ${NAME}, group`));
    await expect(messages(carolPage).getByText('Bringing bread.')).toBeVisible();
    await send(carolPage, 'And wine.');
    await expect(messages(page).getByText('And wine.')).toBeVisible({ timeout: 30_000 });
    captions.endStep('Bob and Carol read and reply; the Groups filter and the unanswered highlight work.');

    // Admin rules: Bob is a member, so no rename, photo or add.
    await clearBanners(bobPage);
    await bobPage.getByRole('link', { name: `Group info for ${NAME}` }).click();
    const bobInfo = bobPage.getByRole('dialog', { name: 'Group info' });
    await expect(bobInfo.getByText(/Creator · admin/)).toBeVisible();
    await expect(bobInfo.getByRole('button', { name: 'Rename' })).toHaveCount(0);
    await expect(bobInfo.getByRole('button', { name: 'Add people' })).toHaveCount(0);
    await bobInfo.getByRole('button', { name: 'Close group info' }).click();

    // Rename (admin): everyone sees the new name and a system line.
    await clearBanners(page);
    await page.getByRole('link', { name: `Group info for ${NAME}` }).click();
    const info1 = page.getByRole('dialog', { name: 'Group info' });
    await info1.getByRole('button', { name: 'Rename' }).click();
    await info1.getByLabel('Group name').fill(RENAMED);
    await info1.getByRole('button', { name: 'Save' }).click();
    await expect(info1.getByRole('heading', { name: RENAMED })).toBeVisible();

    // Remove Carol: a new epoch without her keys.
    await info1.getByRole('button', { name: new RegExp(`Options for ${carol.username}`) }).click();
    await info1.getByRole('button', { name: 'Remove from group' }).click();
    await expect(info1.getByText(/3 members|2 members/).first()).toBeVisible();
    await expect(info1.getByRole('button', { name: new RegExp(`Options for ${carol.username}`) })).toHaveCount(0);
    await info1.getByRole('button', { name: 'Close group info' }).click();
    await send(page, 'Carol has left the table.');
    await expect(messages(page).getByText(new RegExp(`You removed ${carol.username}`))).toBeVisible();
    await expect(messages(bobPage).getByText(`${alice.username} renamed the group to “${RENAMED}”`)).toBeVisible({ timeout: 30_000 });
    await expect(messages(bobPage).getByText('Carol has left the table.')).toBeVisible();
    // Carol (still looking at the group): told once, and the group leaves her list.
    await expect(carolPage.getByText(/You’re no longer in/)).toBeVisible({ timeout: 30_000 });
    await carolPage.goto('/#chats');
    await expect(carolPage.getByRole('button', { name: /, group/ })).toHaveCount(0);
    captions.endStep('Alice renames the group and removes Carol, who can no longer read new messages.');

    // Bob leaves; the next message is encrypted without his devices.
    await bobPage.getByRole('link', { name: `Group info for ${RENAMED}` }).click();
    const bobInfo2 = bobPage.getByRole('dialog', { name: 'Group info' });
    await bobInfo2.getByRole('button', { name: 'Leave group' }).click();
    await bobPage.getByRole('dialog', { name: 'Leave group?' }).getByRole('button', { name: 'Leave group' }).click();
    await expect(bobPage.getByText(`You left “${RENAMED}”`)).toBeVisible();
    await expect(messages(page).getByText(new RegExp(`${bob.username} left`))).toBeVisible({ timeout: 30_000 });
    await send(page, 'Just me now.');
    captions.endStep('Bob leaves; Alice keeps the group.');

    // The server never saw the name or the messages (only the one guidelines check of a name).
    for (const { url, body } of wire) {
      if (url.includes('/chats/group-name/check')) continue;
      for (const secret of [NAME, RENAMED, 'First course at eight.', 'Bringing bread.', 'And wine.', 'Just me now.']) {
        expect(body.includes(secret), `${secret} sent in plaintext to ${url}`).toBe(false);
      }
    }
    await settled(page);
    await page.screenshot({ path: info.outputPath('group-chat.png'), scale: 'css' });
    await captions.save();
  } finally {
    await bobContext.close();
    await carolContext.close();
  }
});
