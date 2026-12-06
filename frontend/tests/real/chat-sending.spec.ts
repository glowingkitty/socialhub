import { expect, test, type BrowserContext, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { proofCaptions } from './proof';
import { account, cliDevice, openAccount, signUp, type Account } from './backend';

// Marco, 6 Dec 2026 (iOS, real account): a sent message showed up only after a long delay. Now it
// is in the chat the moment Send is tapped, with "Sending…" → "Sent" under it, "Not sent · Retry"
// on failure, and the server's copy takes the bubble's place (same id: no jump, no duplicate).
// docs/specs/chat-sending.md; Apple LiveSendingTests.

const log = (page: Page) => page.getByRole('log', { name: 'Messages' });
const bubbles = (page: Page, text: string) => log(page).getByText(text, { exact: true });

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

/** Every API request (the core worker's too) waits `ms` first, like a phone on a mobile network. */
async function networkDelay(context: BrowserContext, ms: number) {
  const api = (url: URL) => url.href.startsWith(API_URL);
  await context.unroute(api).catch(() => {});
  if (!ms) return;
  await context.route(api, async (route) => {
    await new Promise((resolve) => setTimeout(resolve, ms));
    await route.continue().catch(() => {});
  });
}

/** Tap Send and measure, in the page, until the bubble with `text` is in the chat (checked every frame). */
async function timedSend(page: Page, text: string) {
  await page.evaluate((text) => {
    const w = window as unknown as { __tap?: number; __bubble?: number };
    w.__tap = undefined;
    w.__bubble = undefined;
    const tick = () => {
      if (w.__tap !== undefined && document.querySelector('[role="log"]')?.textContent?.includes(text)) {
        w.__bubble = performance.now();
        return;
      }
      requestAnimationFrame(tick);
    };
    requestAnimationFrame(tick);
  }, text);
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
  const send = page.getByRole('button', { name: 'Send', exact: true });
  // The tap: the first click on this very button (capture, before the app's own handler).
  await send.evaluate((button) => button.addEventListener('click', () => {
    const w = window as unknown as { __tap?: number };
    if (w.__tap === undefined) w.__tap = performance.now();
  }, { capture: true, once: true }));
  await send.click();
  await expect(bubbles(page, text)).toBeVisible({ timeout: 45_000 });
  await expect.poll(() => page.evaluate(() => (window as unknown as { __bubble?: number }).__bubble !== undefined)).toBe(true);
  return page.evaluate(() => {
    const w = window as unknown as { __tap?: number; __bubble?: number };
    return Math.round((w.__bubble ?? NaN) - (w.__tap ?? NaN));
  });
}

test('a sent message is in the chat at once, then Sent; a failed one says Not sent · Retry', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const a = account('sender');
  const b = account('sendfren');
  // Its own context: the sender's network delays and failures don't touch it.
  const other = await browser.newContext();
  const friend = await other.newPage();
  try {
    await signUp(page, a);
    await signUp(friend, b);
    // Finding someone by username needs a profile entitlement (test accounts get it from the CLI).
    for (const x of [a, b]) { const cli = cliDevice(); await cli.login(x.email); cli.run(['development-entitlement']); }
    await connect(page, friend, a, b);
    await page.goto('/#chats');
    await page.getByRole('button', { name: 'Start a new chat' }).click();
    await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(b.username) }).click({ timeout: 30_000 });
    await log(page).waitFor();

    // Tap to bubble, with no added delay and with 150 ms per request (a phone on mobile data).
    const timings: Record<string, number> = {};
    for (const delay of [0, 150]) {
      await networkDelay(page.context(), delay);
      timings[`rtt ${delay} ms`] = await timedSend(page, `Timing ${delay}`);
      // Wait until it is on the server (nothing left "Sending…") before the next one.
      await expect(log(page).getByText('Sending…', { exact: true })).toHaveCount(0, { timeout: 45_000 });
    }
    console.log(`[chat-send timing] tap to bubble: ${JSON.stringify(timings)}`);
    captions.endStep('Tap Send: the message is in the chat at once, “Sending…” under it, then “Sent”.');

    // Still sending: "Sending…" under the bubble; the server's copy takes its place (same element).
    await networkDelay(page.context(), 1500);
    await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Same bubble');
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(bubbles(page, 'Same bubble')).toBeVisible({ timeout: 2_000 });
    await expect(log(page).getByText('Sending…', { exact: true })).toBeVisible();
    await bubbles(page, 'Same bubble').evaluate((el) => el.setAttribute('data-test-same', '1'));
    await expect(log(page).getByText('Sending…', { exact: true })).toHaveCount(0, { timeout: 45_000 });
    await expect(log(page).getByText('Sent', { exact: true })).toBeVisible();
    await expect(bubbles(page, 'Same bubble')).toHaveCount(1);
    await expect(bubbles(page, 'Same bubble')).toHaveAttribute('data-test-same', '1');
    await networkDelay(page.context(), 0);

    // Offline: "Not sent · Retry"; Retry sends the same message once.
    const post = (url: URL) => url.href.startsWith(API_URL) && /\/chats\/[^/]+\/messages$/.test(url.pathname);
    await page.context().route(post, (route) => route.request().method() === 'POST' ? route.abort() : route.continue());
    await page.getByRole('textbox', { name: 'Message', exact: true }).fill('Retry me');
    await page.getByRole('button', { name: 'Send', exact: true }).click();
    await expect(bubbles(page, 'Retry me')).toBeVisible({ timeout: 2_000 });
    const retry = log(page).getByRole('button', { name: 'Not sent · Retry' });
    await expect(retry).toBeVisible({ timeout: 45_000 });
    captions.endStep('Offline: the message stays in the chat with “Not sent · Retry”.');
    await page.context().unroute(post);
    await retry.click();
    await expect(retry).toHaveCount(0, { timeout: 45_000 });
    await expect(log(page).getByText('Sent', { exact: true })).toBeVisible({ timeout: 45_000 });
    await expect(bubbles(page, 'Retry me')).toHaveCount(1);
    captions.endStep('Retry: sent once, in place.');

    // The friend gets each message exactly once, in order.
    await friend.goto('/#chats');
    await friend.getByRole('button', { name: new RegExp(`^Open conversation with ${a.username}`) }).first().click({ timeout: 45_000 });
    for (const text of ['Timing 0', 'Timing 150', 'Same bubble', 'Retry me']) {
      await expect(bubbles(friend, text)).toHaveCount(1, { timeout: 45_000 });
    }
  } finally {
    await captions.save();
    await other.close();
  }
});
