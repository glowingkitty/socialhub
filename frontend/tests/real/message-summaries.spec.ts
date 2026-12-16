/**
 * AI summaries sync end-to-end encrypted to every participant (Marco, 14 Dec 2026): a summary made
 * on device A (its browser's on-device model) shows on the other participant's device, which has
 * no model, and on A's second device (history sync). The server only ever sees ciphertext: the
 * summary's text never appears in what leaves the browser.
 */
import { expect, test, type Page, type Request } from '@playwright/test';
import { account, cliDevice, enrollAuthenticator, logIn, openAccount, signUp, type Account } from './backend';

const SUMMARY = 'The workshop moves to Friday in the big room; please set out the tables at five.';
const REPLACEMENT = 'The Friday workshop is in the big room, and the key goes back to reception.';
const MESSAGE = [
  'The workshop moves to Friday because the big room is free then.',
  'We have the big room this time, so we can fit twelve people.',
  'Please set out the tables at five, before the others arrive.',
  'The little lamp is in the cupboard next to the sink.',
  'The key goes back to reception when we leave.',
  'Keep the soldering station unplugged until someone is watching it.',
].join('\n');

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
const log = (page: Page) => page.getByRole('log', { name: 'Messages' });

test('a summary made on one device shows on the other participant and on a second device', async ({ page, browser }) => {
  test.setTimeout(300_000);
  const a = account('suma');
  const b = account('sumb');
  const bobContext = await browser.newContext();
  const secondContext = await browser.newContext();
  const leaked: string[] = [];
  const watch = (r: Request) => { if ([SUMMARY, REPLACEMENT].some((text) => (r.postData() ?? '').includes(text))) leaked.push(r.url()); };
  // Only A's first device has an on-device model.
  await page.addInitScript(({ first, next }: { first: string; next: string }) => {
    let count = 0;
    Object.defineProperty(globalThis, 'Summarizer', {
      value: {
        availability: async () => 'available',
        create: async () => ({ summarize: async () => count++ === 0 ? first : next, destroy: () => {} }),
      },
    });
  }, { first: SUMMARY, next: REPLACEMENT });
  page.on('request', watch);
  try {
    const bob = await bobContext.newPage();
    bob.on('request', watch);
    await signUp(page, a);
    await signUp(bob, b);
    for (const x of [a, b]) { const cli = cliDevice(); await cli.login(x.email); cli.run(['development-entitlement']); }
    await connect(page, bob, a, b);

    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(b.username) }).click();
    await log(page).waitFor();
    await page.getByRole('textbox', { name: 'Message', exact: true }).fill(MESSAGE);
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    const sent = log(page).locator('.chat-message-row').filter({ hasText: 'soldering station' }).last();
    await expect(sent).toHaveAttribute('data-message-id', /.+/, { timeout: 30_000 });
    const row = log(page).locator(`.chat-message-row[data-message-id="${await sent.getAttribute('data-message-id')}"]`);
    await row.click({ button: 'right' });
    await page.locator('.chat-message-menu').getByRole('button', { name: 'Summarize' }).click();
    await expect(row.locator('.message-summary-text')).toHaveText(SUMMARY, { timeout: 30_000 });

    // The other participant, without a model: the same summary on the original message, not as its own bubble.
    await bob.goto('/#chats');
    await bob.getByRole('button', { name: new RegExp(`^Open conversation with ${a.username}`) }).first().click();
    const shown = log(bob).locator('.chat-message-row').filter({ has: bob.locator('.message-summary-text') });
    await expect(shown).toHaveCount(1, { timeout: 60_000 });
    // Pin the row by its id: "Show full message" hides the summary it was found by.
    const bobRow = log(bob).locator(`.chat-message-row[data-message-id="${await shown.getAttribute('data-message-id')}"]`);
    await expect(bobRow.locator('.message-summary-text')).toHaveText(SUMMARY, { timeout: 60_000 });
    await expect(bobRow.getByText('Processed on device with the browser’s built-in model')).toBeVisible();
    await expect(log(bob).getByText('Local AI summary', { exact: true })).toHaveCount(1);
    await bobRow.getByRole('button', { name: 'Show full message' }).click();
    await expect(bobRow.getByText('soldering station', { exact: false })).toBeVisible();

    await row.click({ button: 'right' });
    await page.locator('.chat-message-menu').getByRole('button', { name: 'Summarize again' }).click();
    await expect(row.locator('.message-summary-text')).toHaveText(REPLACEMENT, { timeout: 30_000 });
    await bobRow.getByRole('button', { name: 'Show summary' }).click();
    await expect(bobRow.locator('.message-summary-text')).toHaveText(REPLACEMENT, { timeout: 60_000 });
    const previews = bob.getByRole('button', { name: new RegExp(`^Open conversation with ${a.username}`) }).locator('.excerpt');
    await expect(previews.first()).toContainText('The workshop moves to Friday because');
    for (const preview of await previews.all()) await expect(preview).not.toContainText('AI summary');

    // A's second device (history sync).
    const second = await secondContext.newPage();
    second.on('request', watch);
    await logIn(second, a, await enrollAuthenticator(page));
    await second.goto('/#chats');
    await second.getByRole('button', { name: new RegExp(`^Open conversation with ${b.username}`) }).first().click();
    await expect(log(second).locator('.message-summary-text')).toHaveText(REPLACEMENT, { timeout: 60_000 });
    expect(leaked).toEqual([]);
  } finally {
    await bobContext.close();
    await secondContext.close();
  }
});
