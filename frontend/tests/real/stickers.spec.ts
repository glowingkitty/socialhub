/**
 * Own sticker packs against the real server and the WASM core (docs/specs/stickers.md): a
 * Telegram pack imported through the server's Bot API helper (a local mock with synthetic
 * fixtures, scripts/e2b/web-stack.sh), its stickers sent to someone without the pack, who sees
 * them in all three formats and can add the pack from the shared link; the pack syncs to the
 * sender's second device. Nothing about the pack is readable in what leaves the browser.
 */
import { expect, test, type Page, type Request } from '@playwright/test';
import { account, cliDevice, enrollAuthenticator, logIn, openAccount, signUp, type Account } from './backend';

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

test('an imported Telegram pack is sent, shown to someone without it, and syncs to a second device', async ({ page, browser }) => {
  test.setTimeout(300_000);
  const a = account('stpa');
  const b = account('stpb');
  const bobContext = await browser.newContext();
  const secondContext = await browser.newContext();
  const leaked: string[] = [];
  const watch = (r: Request) => {
    const body = r.postData() ?? '';
    for (const marker of ['Fixture pack', 'fixture_pack', 't.me/addstickers']) if (body.includes(marker) && !r.url().includes('/stickers/telegram/')) leaked.push(`${r.url()} ${marker}`);
  };
  page.on('request', watch);
  try {
    const bob = await bobContext.newPage();
    await signUp(page, a);
    await signUp(bob, b);
    for (const x of [a, b]) { const cli = cliDevice(); await cli.login(x.email); cli.run(['development-entitlement']); }
    await connect(page, bob, a, b);

    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(b.username) }).click();
    await log(page).waitFor();
    await page.getByRole('button', { name: 'Show emoji and stickers' }).click();
    await page.getByRole('tab', { name: /Stickers/ }).click();
    await page.getByRole('button', { name: 'Manage sticker packs' }).click();
    const dialog = page.getByRole('dialog');
    await dialog.getByRole('button', { name: 'Import from Telegram' }).click();
    await dialog.getByLabel('Telegram pack link').fill('t.me/addstickers/missing_pack');
    await dialog.getByRole('button', { name: 'Find pack' }).click();
    await expect(dialog.getByRole('alert')).toHaveText(/No public sticker pack has this name/);
    await dialog.getByLabel('Telegram pack link').fill('https://t.me/addstickers/fixture_pack');
    await dialog.getByRole('button', { name: 'Find pack' }).click();
    await dialog.getByRole('button', { name: 'Add to my stickers' }).click();
    await expect(dialog.getByRole('status').filter({ hasText: '3 of 3 imported.' })).toBeVisible({ timeout: 60_000 });
    await dialog.getByRole('button', { name: 'Open pack' }).click();
    await dialog.getByLabel(/Send this pack’s link with its stickers/).check();
    await dialog.getByRole('button', { name: 'Show in picker' }).click();
    for (const emoji of ['😀', '🎉', '🐝']) {
      await page.getByRole('button', { name: `Send sticker: ${emoji} from Fixture pack` }).click();
      await expect(log(page).getByRole('img', { name: `Sticker: ${emoji} from Fixture pack` }).last()).toBeVisible({ timeout: 30_000 });
    }

    // Bob has no such pack and sees all three, plus "Add this pack".
    await bob.goto('/#chats');
    await bob.getByRole('button', { name: new RegExp(`^Open conversation with ${a.username}`) }).first().click();
    for (const [emoji, format] of [['😀', 'webp'], ['🎉', 'tgs'], ['🐝', 'webm']]) {
      const sticker = log(bob).getByRole('img', { name: `Sticker: ${emoji} from Fixture pack` });
      await expect(sticker).toBeVisible({ timeout: 30_000 });
      await expect(sticker).toHaveAttribute('data-format', format);
      await expect(sticker.locator('img, svg, video').first()).toBeVisible({ timeout: 30_000 });
    }
    await log(bob).getByRole('button', { name: 'Add this pack' }).first().click();
    await expect(bob.getByRole('dialog', { name: 'Import from Telegram' }).getByLabel('Telegram pack link')).toHaveValue('https://t.me/addstickers/fixture_pack');

    // The sender's second device has the pack.
    const second = await secondContext.newPage();
    await logIn(second, a, await enrollAuthenticator(page));
    await second.goto('/#chats');
    await second.getByRole('button', { name: new RegExp(`^Open conversation with ${b.username}`) }).first().click();
    await second.getByRole('button', { name: 'Show emoji and stickers' }).click();
    await second.getByRole('tab', { name: /Stickers/ }).click();
    await second.getByRole('button', { name: 'Fixture pack' }).click();
    await expect(second.getByRole('button', { name: /^Send sticker: .* from Fixture pack$/ })).toHaveCount(3);
    expect(leaked).toEqual([]);
  } finally {
    await bobContext.close();
    await secondContext.close();
  }
});
