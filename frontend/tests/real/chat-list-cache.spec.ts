import { expect, test, type BrowserContext, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { proofCaptions } from './proof';
import { acceptProfileSheet, account, guestName, logIn, opened, openAccount, showToCamera, signUp, signedIn, type Account } from './backend';

// Marco, 6 Dec 2026: Chats must never flash "no chats" and must show the list at once. The list
// comes from this browser's encrypted cache (IndexedDB, non-extractable AES-GCM key) while the
// one-request sync (`/chats?details=true`) runs; skeleton rows while nothing is known yet.
// docs/specs/chat-list.md; Apple ChatListCacheTests.

const row = (page: Page, name: string) => page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) });
const skeleton = (page: Page) => page.getByRole('status').filter({ hasText: 'Loading your chats' });
const noChats = (page: Page) => page.getByText('No matching conversations.');

/** Holds the chat list sync (worker requests included) until `release()`. */
async function holdChatSync(context: BrowserContext) {
  let release!: () => void;
  const gate = new Promise<void>((resolve) => (release = resolve));
  let held = 0;
  const matches = (url: URL) => url.pathname.endsWith('/chats') && url.searchParams.get('details') === 'true';
  await context.route(matches, async (route) => {
    held += 1;
    await gate;
    // A reload aborts a held request; then there is nothing to continue.
    await route.continue().catch(() => {});
  });
  return { release: () => { release(); }, held: () => held, stop: () => context.unroute(matches) };
}

/** The sealed record and its key as stored (never decrypted here). */
async function stored(page: Page) {
  return page.evaluate(async () => {
    const db = await new Promise<IDBDatabase | null>((resolve) => {
      const request = indexedDB.open('socialhub-chat-list-v1');
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => resolve(null);
    });
    if (!db || !db.objectStoreNames.contains('lists')) { db?.close(); return null; }
    const get = <T,>(store: string, key: string) => new Promise<T | undefined>((resolve) => {
      const request = db.transaction(store).objectStore(store).get(key);
      request.onsuccess = () => resolve(request.result as T | undefined);
      request.onerror = () => resolve(undefined);
    });
    const record = await get<{ iv: Uint8Array; data: ArrayBuffer | Uint8Array }>('lists', 'current');
    const key = await get<CryptoKey>('keys', 'list');
    db.close();
    if (!record || !key) return null;
    const bytes = new Uint8Array(record.data instanceof ArrayBuffer ? record.data : record.data.buffer);
    // Opened here only to check what was saved (the key works inside this page, never outside it).
    let opened = '';
    try {
      const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: record.iv as Uint8Array<ArrayBuffer>, additionalData: new TextEncoder().encode('socialhub-chat-list:1') }, key, bytes as Uint8Array<ArrayBuffer>);
      opened = new TextDecoder().decode(plain);
    } catch { /* stays empty */ }
    return { size: bytes.length, text: new TextDecoder('latin1').decode(bytes), opened, extractable: key.extractable, algorithm: key.algorithm.name };
  });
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

  await acceptProfileSheet(friend, friendName);
  await friend.getByRole('dialog', { name: 'Where did you meet?' }).getByRole('button', { name: 'Skip', exact: true }).click();
  await showToCamera(friend, null);
}

async function reloadChats(page: Page, a: Account) {
  await page.goto('/#chats');
  await page.reload();
  await opened(page);
  await signedIn(page, a);
}

test('the chat list shows from the encrypted cache before the sync answers, and sign-out removes it', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const captions = proofCaptions(info);
  const a = account('chatcache');
  const friendName = guestName('cachefren');
  const friend = await browser.newPage();
  try {
    await signUp(page, a);
    await connectByQr(page, friend, friendName);
    await friend.goto('/#chats');
    await friend.getByRole('button', { name: 'Start a new chat' }).click();
    await friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) }).click({ timeout: 30_000 });
    await friend.getByRole('textbox', { name: 'Message', exact: true }).fill('Cached hello');
    await friend.getByRole('button', { name: 'Send', exact: true }).click();

    await reloadChats(page, a);
    await expect(row(page, friendName)).toBeVisible({ timeout: 45_000 });
    await expect(row(page, friendName)).toContainText('Cached hello', { timeout: 45_000 });
    captions.endStep('An account with a chat: the list syncs once and is sealed on this device.');

    // Saved sealed: a non-extractable AES-GCM key; no name or message readable at rest.
    // The saved list has the chat and its last message (sealed a second after each change).
    await expect.poll(async () => (await stored(page))?.opened ?? '', { timeout: 20_000 }).toContain('Cached hello');
    expect((await stored(page))!.opened).toContain(friendName);
    const sealed = (await stored(page))!;
    expect(sealed.extractable).toBe(false);
    expect(sealed.algorithm).toBe('AES-GCM');
    expect(sealed.text).not.toContain(friendName);
    expect(sealed.text).not.toContain('Cached hello');
    expect(sealed.text).not.toContain(a.username);

    // Next visit with the sync held back: the row and its preview are there at once, no skeleton,
    // never "no chats".
    const hold = await holdChatSync(page.context());
    const marks: string[] = [];
    page.on('console', (message) => { if (message.text().startsWith('[socialhub')) marks.push(message.text()); });
    await page.reload();
    await expect(row(page, friendName)).toBeVisible({ timeout: 10_000 }).catch(async (error) => {
      console.log(`[chat-list debug] console: ${marks.join(' | ')}`);
      console.log(`[chat-list debug] page: ${(await page.locator('main').innerText().catch(() => '')).slice(0, 600)}`);
      throw error;
    });
    const drawn = await page.evaluate(() => performance.getEntriesByName('socialhub:chat-list:cache')[0]?.startTime ?? -1);
    expect(drawn).toBeGreaterThanOrEqual(0);
    console.log(`[chat-list timing] cached rows drawn at ${Math.round(drawn)} ms after navigation (sync held)`);
    await expect(row(page, friendName)).toContainText('Cached hello');
    await expect(noChats(page)).toHaveCount(0);
    await expect(skeleton(page)).toHaveCount(0);
    captions.endStep('Reload with the server held back: the chat and its last message show at once from the encrypted cache.');
    await expect.poll(hold.held, { timeout: 45_000 }).toBeGreaterThan(0);
    hold.release();
    await hold.stop();
    await signedIn(page, a);
    await expect(row(page, friendName)).toContainText('Cached hello');
    await expect.poll(() => marks.some((m) => m.includes('first sync')), { timeout: 45_000 }).toBe(true);
    console.log(`[chat-list timing] ${marks.join(' | ')}`);

    // Sign-out leaves nothing behind.
    const sheet = await openAccount(page);
    await sheet.getByRole('button', { name: 'Sign out' }).click();
    // No passkey or recovery key: sign-out asks to protect the account first (docs/specs/login.md).
    await page.getByRole('dialog', { name: 'Before you sign out' }).getByRole('button', { name: 'Sign out anyway' }).click();
    await expect(page.getByRole('heading', { name: 'SocialHub', exact: true })).toBeVisible();
    expect(await stored(page)).toBeNull();
    captions.endStep('Sign out: the cached list is gone from this browser.');
  } finally {
    await captions.save();
    await friend.close();
  }
});

test('with no cached list: skeleton rows until the sync confirms there are no chats', async ({ page }, info) => {
  test.setTimeout(150_000);
  const captions = proofCaptions(info);
  const a = account('chatskel');
  await signUp(page, a);
  await page.goto('/#chats');
  await expect(noChats(page)).toBeVisible({ timeout: 45_000 });

  // A browser without the cache (another device, cleared storage): rows load, nothing claims empty.
  await page.evaluate(() => new Promise<void>((resolve) => {
    const request = indexedDB.deleteDatabase('socialhub-chat-list-v1');
    request.onsuccess = request.onerror = request.onblocked = () => resolve();
  }));
  const hold = await holdChatSync(page.context());
  await page.reload();
  await opened(page);
  await expect(skeleton(page)).toBeVisible({ timeout: 30_000 });
  await expect(noChats(page)).toHaveCount(0);
  captions.endStep('No cached list and the sync held back: skeleton rows, never “No matching conversations.”');
  await expect.poll(hold.held, { timeout: 45_000 }).toBeGreaterThan(0);
  await expect(noChats(page)).toHaveCount(0);
  hold.release();
  await hold.stop();
  await expect(noChats(page)).toBeVisible({ timeout: 45_000 });
  await expect(skeleton(page)).toHaveCount(0);
  captions.endStep('The sync confirmed there are no chats: now the empty state.');
  await captions.save();
});

test('the recovery key recommendation appears once after three sent messages @phone', async ({ page, browser }, info) => {
  test.setTimeout(180_000);
  const a = account('recoverychat');
  const friendName = guestName('rkfriend');
  const desktop = await browser.newPage({ viewport: { width: 1440, height: 900 } });
  const friend = await browser.newPage();
  const captions = proofCaptions(info);
  try {
    await page.addInitScript(() => localStorage.setItem("socialhub-test-protect-card", "1"));
    await signUp(desktop, a);
    await logIn(page, a);
    await connectByQr(desktop, friend, friendName);
    await friend.goto('/#chats');
    await friend.getByRole('button', { name: 'Start a new chat' }).click();
    await friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) }).click({ timeout: 30_000 });
    await friend.getByRole('textbox', { name: 'Message', exact: true }).fill('Hello there');
    await friend.getByRole('button', { name: 'Send', exact: true }).click();

    await reloadChats(page, a);
    await row(page, friendName).click();
    const conversation = page.getByRole('log', { name: 'Messages' });
    await expect(conversation.getByText('Hello there', { exact: true })).toBeVisible();
    await expect(conversation.getByText(/^This device is being added/)).toHaveCount(0);
    const card = page.getByRole('region', { name: 'Protect your chat history' });
    const composer = page.getByRole('textbox', { name: 'Message', exact: true });
    const send = page.getByRole('button', { name: 'Send', exact: true });
    captions.begin();
    for (const text of ['Good to hear from you', 'I have a few photos', 'I will send them tomorrow']) {
      await expect(card).toHaveCount(0);
      await composer.fill(text);
      await send.click();
      await expect(friend.getByRole('log', { name: 'Messages' }).getByText(text, { exact: true })).toBeVisible();
    }
    await expect(card).toBeVisible();
    captions.endStep('After three sent messages, SocialHub recommends a recovery key in the chat.');
    if (process.env.SOCIALHUB_EXPORT_PROOF === '1') {
      await page.screenshot({ path: info.outputPath('recovery-key-chat-card.png') });
    }
    await card.getByRole('button', { name: 'Not now' }).click();
    await expect(card).toHaveCount(0);
    captions.endStep('Dismiss the card. The recovery key stays available in Security settings.');
    await page.reload();
    await opened(page);
    await signedIn(page, a);
    await expect(page.getByRole('log', { name: 'Messages' })
      .getByText('I will send them tomorrow', { exact: true })).toBeVisible();
    await expect(card).toHaveCount(0);
  } finally {
    await captions.save();
    await friend.close();
    await desktop.close();
  }
});

test('a cached transcript opens after reload while all API requests are held', async ({ page, browser }, info) => {
  test.setTimeout(240_000);
  const a = account('pagecache');
  const friendName = guestName('pagefriend');
  const friend = await browser.newPage();
  const captions = proofCaptions(info);
  const api = (url: URL) => url.href.startsWith(API_URL);
  let release!: () => void;
  const gate = new Promise<void>(resolve => { release = resolve; });
  try {
    await signUp(page, a);
    await connectByQr(page, friend, friendName);
    await friend.goto('/#chats');
    await friend.getByRole('button', { name: 'Start a new chat' }).click();
    await friend.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: new RegExp(a.username) }).click();
    const notes = ['A message outside the list preview', 'A second local message', 'The last line of the chat'];
    for (const note of notes) {
      await friend.getByRole('textbox', { name: 'Message', exact: true }).fill(note);
      await friend.getByRole('button', { name: 'Send', exact: true }).click();
      await expect(friend.getByRole('log').getByText(note, { exact: true })).toBeVisible();
      await expect(friend.getByRole('log').getByText('Sending…', { exact: true })).toHaveCount(0, { timeout: 45_000 });
    }
    await reloadChats(page, a);
    await expect.poll(async () => (await stored(page))?.opened, { timeout: 45_000 }).toContain(notes[2]);
    // The list cache alone can show the latest line, never the older two.
    expect((await stored(page))!.opened).not.toContain(notes[0]);
    let held = 0;
    await page.context().route(api, async route => {
      held++;
      await gate;
      await route.continue().catch(() => {});
    });
    captions.begin();
    await page.reload();
    await row(page, friendName).click({ timeout: 10_000 });
    const log = page.getByRole('log', { name: 'Messages' });
    for (const note of notes) await expect(log.getByText(note, { exact: true })).toBeVisible({ timeout: 8_000 });
    await expect.poll(() => page.evaluate(() => performance.getEntriesByName('socialhub:chat-page:device').length)).toBeGreaterThan(0);
    await expect.poll(() => held).toBeGreaterThan(0);
    captions.endStep('With every API request held, all three messages appear from this device after reload.');
    release();
    await page.context().unroute(api);
    await signedIn(page, a);
  } finally {
    release();
    await captions.save();
    await friend.close();
  }
});
