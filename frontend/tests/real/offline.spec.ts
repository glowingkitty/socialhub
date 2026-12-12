import { expect, test, type BrowserContext, type Page } from '@playwright/test';
import { proofCaptions } from './proof';
import { API_URL } from '../../playwright.real.config';
import { acceptProfileSheet, account, guestName, opened, showToCamera, signUp, signedIn } from './backend';

// Marco, 8 Dec 2026: offline, a chat showed only "This message was deleted" entries; texts, voice
// messages and media came back only online. The whole decrypted history now renders from the
// encrypted core journal (chat_messages `local`), the newest posts come from the sealed feed, and
// a small banner says the device is offline. docs/specs/offline.md; Apple OfflineCacheTests.

const banner = (page: Page) => page.getByTestId('offline-banner');

/** Airplane mode for the API (the page itself still loads from the local preview server). */
async function cutApi(context: BrowserContext) {
  const matches = (url: URL) => url.href.startsWith(API_URL);
  await context.route(matches, (route) => route.abort('internetdisconnected'));
  return () => context.unroute(matches);
}

async function connectByQr(owner: Page, friend: Page, friendName: string) {
  await owner.getByRole('button', { name: 'Share your profile' }).first().click();
  const qr = owner.getByRole('img', { name: 'Your SocialHub connection QR code' });
  await expect(qr).toBeVisible({ timeout: 30_000 });
  const png = Buffer.from((await qr.getAttribute('src'))!.split(',')[1], 'base64');
  await friend.goto('/#people');
  await opened(friend);
  await showToCamera(friend, png);
  await friend.getByRole('button', { name: 'Add contact', exact: true }).click();
  await friend.getByRole('menuitem', { name: 'Add contact', exact: true }).click();
  await acceptProfileSheet(friend, friendName);
  await friend.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click();
  await showToCamera(friend, null);
}

test('offline after a restart: the whole chat history and the newest posts show, with the offline banner', async ({ page, browser }, info) => {
  test.setTimeout(300_000);
  const captions = proofCaptions(info);
  const a = account('offline');
  const friendName = guestName('offfren');
  const friend = await browser.newPage();
  try {
    await signUp(page, a);
    await connectByQr(page, friend, friendName);
    await friend.goto('/#chats');
    await friend.getByRole('button', { name: 'Start a new chat' }).click();
    await friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) }).click({ timeout: 30_000 });
    for (const text of ['Table at eight', 'Bring the bread', 'See you there']) {
      await friend.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
      await friend.getByRole('button', { name: 'Send', exact: true }).click();
      await expect(friend.locator('#chat-messages')).toContainText(text, { timeout: 30_000 });
    }

    // Online: the chat is read once (its history is now in this device's encrypted journal).
    await page.goto('/#chats');
    await page.getByRole('button', { name: new RegExp(`^Open conversation with ${friendName}`) }).click({ timeout: 45_000 });
    const log = page.locator('#chat-messages');
    for (const text of ['Table at eight', 'Bring the bread', 'See you there']) await expect(log).toContainText(text, { timeout: 45_000 });
    await expect(banner(page)).toHaveCount(0);

    // A post of the account, so the feed has something to keep.
    await page.goto('/#posts');
    await page.getByRole('button', { name: 'Create post', exact: true }).click();
    const composer = page.getByRole('form', { name: 'Create a post' });
    await composer.getByRole('textbox', { name: 'Your post' }).fill('Soup night on Friday');
    await composer.getByRole('button', { name: 'Post', exact: true }).click();
    await expect(page.locator('[data-pinned-post]')).toContainText('Soup night on Friday', { timeout: 30_000 });
    // The sealed feed is written a moment after the feed changed.
    await expect.poll(() => page.evaluate(() => new Promise<boolean>((resolve) => {
      const request = indexedDB.open('socialhub-feed-v1');
      request.onsuccess = () => {
        const db = request.result;
        if (!db.objectStoreNames.contains('lists')) { db.close(); return resolve(false); }
        const get = db.transaction('lists').objectStore('lists').get('current');
        get.onsuccess = () => { db.close(); resolve(!!get.result); };
        get.onerror = () => { db.close(); resolve(false); };
      };
      request.onerror = () => resolve(false);
    })), { timeout: 20_000 }).toBe(true);
    captions.endStep('Online: the chat was read once and the newest posts were sealed on this device.');

    // Restart offline: the API can't be reached and the browser says it is offline.
    const restore = await cutApi(page.context());
    await page.goto('/#chats');
    await page.reload();
    // The test cuts the API before restart. Let the local static server finish loading
    // WASM and confirm the account reopened from its journal before cutting all requests.
    await signedIn(page, a);
    await page.context().setOffline(true);
    await page.getByRole('button', { name: new RegExp(`^Open conversation with ${friendName}`) }).click({ timeout: 45_000 });
    for (const text of ['Table at eight', 'Bring the bread', 'See you there']) await expect(log).toContainText(text, { timeout: 20_000 });
    await expect(page.getByRole('region', { name: /^Conversation with/ }).getByTestId('offline-banner')).toContainText(/You’re offline · showing (messages as of \d{1,2} ?\w*,? ?\d{2}:\d{2}|saved messages)/);
    captions.endStep('Offline after a restart: every message shows from the encrypted journal, with the offline line.');

    await page.evaluate(() => { location.hash = '#posts'; }); // in-app: no page load while offline
    await expect(page.locator('[data-pinned-post]')).toContainText('Soup night on Friday', { timeout: 20_000 });
      // Wide screens keep the chat beside Posts (with its own line): Posts' line is in the main area.
    await expect(page.locator('#main-content').getByTestId('offline-banner')).toHaveText('You’re offline · this may be out of date');
    captions.endStep('Posts offline: the newest posts from the sealed feed, and the offline line.');

    // Back online: the banner goes and the feed refreshes by itself.
    await page.context().setOffline(false);
    await restore();
    await expect(banner(page)).toHaveCount(0);
    await signedIn(page, a);
    await expect(page.locator('[data-pinned-post]')).toContainText('Soup night on Friday');
    captions.endStep('Back online: the offline line goes and the feed refreshes.');
  } finally {
    await friend.close();
  }
});
