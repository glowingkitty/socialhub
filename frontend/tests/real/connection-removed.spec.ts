import { execFileSync } from 'node:child_process';
import { readFileSync, readdirSync } from 'node:fs';
import path from 'node:path';
import { expect, test, type Browser, type Page } from '@playwright/test';
import { API_URL } from '../../playwright.real.config';
import { knowButton, removeChoice } from '../person';
import { MAILBOX, account, cliDevice, dismissPlanWelcomeWhenShown, fillPrivateName, logIn, opened, signUp, signedInMarker, startSignUp } from './backend';
import { openDeleteAccount } from '../settings';
import { editAbout } from './own-about';
import { mockPrivatePhotoChecker } from './profile-photo-fixture';

// After a connection ends, what a person showed to people they've met is gone from this app: their
// private photo and background, their private name and About me; also after a reload and from the posts
// saved on this device. (What someone saw before can't be taken back.)
const COLORS = { 'private photo': [170, 110, 50], 'private background': [20, 160, 60], 'private photo, new': [215, 90, 40], 'public photo': [20, 80, 160], 'public background': [120, 40, 160] } as const;
const sql = (statement: string) => execFileSync('psql', ['-h', '127.0.0.1', '-p', '5457', '-U', 'socialhub', '-d', 'socialhub', '-v', 'ON_ERROR_STOP=1', '-tA', '-c', statement],
  { env: { ...process.env, PGPASSWORD: 'development-only-socialhub' } }).toString().trim();
async function plain(page: Page, [r, g, b]: readonly number[]) {
  const data = await page.evaluate((color) => {
    const canvas = document.createElement('canvas');
    canvas.width = 1200;
    canvas.height = 1000;
    const paint = canvas.getContext('2d')!;
    paint.fillStyle = color;
    paint.fillRect(0, 0, 1200, 1000);
    return canvas.toDataURL('image/jpeg', 0.95).split(',')[1];
  }, `rgb(${r},${g},${b})`);
  return { name: 'plain.jpg', mimeType: 'image/jpeg', buffer: Buffer.from(data, 'base64') };
}

/** Everything of the friend's on the page, wherever it is: pictures by their colour, words by their text. */
const seen = (page: Page, words: Record<string, string>) => page.evaluate(async ({ colors, words }) => {
  const found = new Set<string>(), known = new Map<string, string>();
  const which = async (src: string) => {
    try {
      const bitmap = await createImageBitmap(await (await fetch(src)).blob());
      const paint = new OffscreenCanvas(1, 1).getContext('2d')!;
      paint.drawImage(bitmap, bitmap.width >> 1, bitmap.height >> 1, 1, 1, 0, 0, 1, 1);
      const pixel = paint.getImageData(0, 0, 1, 1).data;
      return Object.entries(colors).find(([, color]) => color.every((value, i) => Math.abs(value - pixel[i]) < 14))?.[0] ?? '';
    } catch {
      return '';
    }
  };
  for (const element of document.querySelectorAll('body *')) {
    const name = (typeof element.className === 'string' && element.className.split(' ')[0]) || element.tagName.toLowerCase();
    const text = [...element.childNodes].filter(({ nodeType }) => nodeType === 3).map(({ textContent }) => textContent).join(' ') + ` ${element.getAttribute('aria-label') ?? ''}`;
    for (const [word, value] of Object.entries(words)) if (text.includes(value)) found.add(`${word} in ${name}`);
    const sources = element instanceof HTMLImageElement ? [element.src] : [];
    for (const [, url] of getComputedStyle(element).backgroundImage.matchAll(/url\("([^"]+)"\)/g)) sources.push(url);
    for (const src of sources) {
      if (!src || src.startsWith('data:image/svg')) continue;
      if (!known.has(src)) known.set(src, await which(src));
      if (known.get(src)) found.add(`${known.get(src)} in ${name}`);
    }
  }
  return [...found].sort();
}, { colors: COLORS, words });
const open = (page: Page, where: string) => page.evaluate((url) => {
  history.pushState(null, '', url);
  dispatchEvent(new PopStateEvent('popstate'));
  dispatchEvent(new HashChangeEvent('hashchange'));
}, `/${where}`);

/** A viewer and a friend who met: the friend has private and public pictures, a post and a chat with the viewer. */
async function twoWhoMet(viewer: Page, browser: Browser, listed: boolean) {
  sql('UPDATE accounts SET discovery_listed=false');
  const me = account('stays'), other = account('leaves');
  const mark = Math.random().toString(36).slice(2, 7);
  const words = { 'private name': `Zora ${mark}`, 'private about me': `Only for people I met ${mark}` };
  await signUp(viewer, me);
  const context = await browser.newContext({ baseURL: 'http://localhost:5188', viewport: { width: 1440, height: 900 } });
  await mockPrivatePhotoChecker(context);
  const friend = await context.newPage();
  await dismissPlanWelcomeWhenShown(friend);
  await startSignUp(friend, other);
  const first = friend.getByRole('dialog', { name: 'Introduce yourself' }), second = friend.getByRole('dialog', { name: 'Add a public photo' });
  for (const [step, kind] of [[first, 'private'], [second, 'public']] as const) {
    await step.getByLabel(`Choose a ${kind} photo`).setInputFiles(await plain(friend, COLORS[`${kind} photo`]));
    await step.getByRole('button', { name: 'Use this photo' }).click();
    await expect(step.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible({ timeout: 30_000 });
    if (kind === 'private') await fillPrivateName(friend, words['private name']);
    else await step.getByRole('button', { name: 'Continue' }).click();
  }
  const third = friend.getByRole('dialog', { name: 'Add a background' });
  for (const kind of ['private', 'public'] as const) {
    await third.getByLabel(`Choose a ${kind} background`).setInputFiles(await plain(friend, COLORS[`${kind} background`]));
    const slot = third.locator(`.profile-background-picker.${kind}`);
    await slot.getByRole('button', { name: 'Use this picture' }).click();
    await expect(slot.getByRole('status')).toHaveText('Saved.', { timeout: 30_000 });
  }
  await third.getByRole('button', { name: 'Continue' }).click();
  for (const name of ['What are you into?', 'Add your people']) await friend.getByRole('dialog', { name }).getByRole('button', { name: 'Skip for now' }).click();
  await friend.getByRole('button', { name: 'Your profile', exact: true }).click();
  await friend.getByRole('tab', { name: 'About me', exact: true }).first().click();
  await editAbout(friend, 'about-private', words['private about me']);

  const id = (username: string) => sql(`SELECT id FROM accounts WHERE username='${username}'`);
  const friendId = id(other.username);
  sql(`UPDATE accounts SET discovery_listed=${listed} WHERE id='${friendId}'`);
  const [mine, theirs] = [cliDevice(), cliDevice()];
  await mine.login(me.email);
  await theirs.login(other.email);
  const connect = () => {
    const link = theirs.text(['connection-code', '--once']).split('\n').find((line) => line.includes('/connect#'))!;
    theirs.run(['accept', mine.run(['scan-connection-code', new URLSearchParams(link.split('#')[1]).get('c')!]).id]);
  };
  connect();
  for (const device of [mine, theirs]) device.run(['development-entitlement']);
  // Following keeps their public posts in the feed after the connection ended.
  mine.run(['follow', friendId]);
  theirs.run(['post', 'A public note', '--audience', 'public']);
  const chat = (theirs.run(['chat-create', id(me.username)]) as { id: string }).id;
  theirs.run(['chat-send', chat, 'Hello from before']);

  const profile = `?panel=profile:acct:${friendId}#people`;
  const places: [string, () => Promise<unknown>][] = [
    ['People', () => open(viewer, '#people')],
    ['profile', () => open(viewer, profile)],
    ['About me', async () => { await open(viewer, profile); await viewer.getByRole('tab', { name: 'About me', exact: true }).first().click(); }],
    ['chat list', () => open(viewer, '#chats')],
    ['chat', () => open(viewer, `?panel=chat:${chat}#chats`)],
    ['posts', () => open(viewer, '#posts')],
    ['message banner', async () => {
      await open(viewer, '#people');
      theirs.run(['chat-send', chat, `News ${Math.random().toString(36).slice(2, 6)}`]);
      await expect(viewer.locator('.notification-avatar').first()).toBeVisible({ timeout: 30_000 });
    }],
  ];
  const privateIn = async () => (await seen(viewer, words)).filter((entry) => entry.startsWith('private'));
  await viewer.goto('/#people');
  await opened(viewer);
  await open(viewer, profile);
  await expect.poll(async () => (await privateIn()).join(), { timeout: 90_000 }).toMatch(/background[^]*name[^]*photo/);
  // Seen with the posts too: the author's private photo is saved with them on this device.
  await open(viewer, '#posts');
  await expect.poll(privateIn, { timeout: 60_000 }).toContain('private photo in avatar');
  await viewer.waitForTimeout(4_000);
  return { friend, context, places, profile, privateIn, seen: () => seen(viewer, words), words, me, other, connect };
}
async function remove(page: Page) {
  await knowButton(page).first().click();
  await removeChoice(page).click();
  await page.getByRole('dialog', { name: /^Remove your connection/ }).getByRole('button', { name: 'Remove connection' }).click();
}
/** The friend's side of a removal. */
async function friendRemoves(friend: Page, username: string) {
  await friend.goto('/#people');
  await opened(friend);
  await friend.getByRole('button', { name: new RegExp(`^View ${username}'s profile`) }).first().click({ timeout: 60_000 });
  await remove(friend);
  await ended(username);
}
/** The server has ended the connection for both: from here on it refuses the private photo. */
const ended = (username: string) => expect.poll(() => sql(`SELECT bool_or(active) FROM connections WHERE (SELECT id FROM accounts WHERE username='${username}') IN (owner_id, peer_id)`), { timeout: 30_000 }).toBe('f');
/** Everything private that shows in the first `ms` after a page load, with when it did. */
async function duringStart(page: Page, privateIn: () => Promise<string[]>, ms = 8_000) {
  const all = new Set<string>(), until = Date.now() + ms;
  let post = 0, first = 0, last = 0;
  while (Date.now() < until) {
    const [now, posts] = await page.evaluate(() => [Math.round(performance.now()), document.querySelectorAll('.post-head').length]).catch(() => [0, 0]);
    if (posts) post ||= now;
    for (const entry of await privateIn().catch(() => [])) {
      all.add(entry);
      first ||= now;
      last = now;
    }
    await page.waitForTimeout(50);
  }
  console.log(`[start] first post ${post} ms, private from ${first || '-'} to ${last || '-'} ms after opening the page`);
  return [...all];
}

for (const by of ['this account', 'the other one'] as const) for (const listed of [true, false])
  test(`removed by ${by} (${listed ? 'listed' : 'not listed'} nearby): nothing private of theirs is left anywhere @phone`, async ({ page, browser }) => {
    test.setTimeout(480_000);
    const { friend, context, places, profile, privateIn, seen, me } = await twoWhoMet(page, browser, listed);
    try {
      await open(page, profile);
      await expect.poll(privateIn).not.toHaveLength(0);
      await (by === 'this account' ? remove(page) : friendRemoves(friend, me.username));
      await expect.poll(privateIn, { message: 'the open profile', timeout: 30_000 }).toEqual([]);
      await expect.poll(async () => (await seen()).join(), { message: 'the public ones follow', timeout: 30_000 }).toMatch(/public background[^]*public photo/);
      for (const [name, go] of places) {
        await go();
        await page.waitForTimeout(1_500);
        expect.soft(await privateIn(), name).toEqual([]);
      }
      await page.goto('about:blank');
      await page.goto('/#posts');
      expect.soft(await duringStart(page, privateIn), 'while the page starts again').toEqual([]);
      for (const [name, go] of places) {
        await go();
        await page.waitForTimeout(1_500);
        expect.soft(await privateIn(), `${name}, after a reload`).toEqual([]);
      }
    } finally {
      await context.close();
    }
  });

test('a question that fails removes nobody; removed while the app was closed shows nothing at the next start @phone', async ({ page, browser }) => {
  test.setTimeout(480_000);
  const { friend, context, privateIn, me } = await twoWhoMet(page, browser, true);
  const questions = (url: URL) => url.href.startsWith(`${API_URL}/connections`);
  try {
    await page.goto('about:blank');
    await page.route(questions, (route) => route.abort());
    await page.goto('/#posts');
    await expect.poll(privateIn, { message: 'a contact keeps their photo', timeout: 30_000 }).toContain('private photo in avatar');
    await page.goto('about:blank');
    await page.goto('/#chats');
    await expect.poll(privateIn, { message: 'and in the chat list', timeout: 30_000 }).toContain('private photo in portrait');
    await page.waitForTimeout(3_000);
    await page.unroute(questions);

    await page.goto('about:blank');
    await friendRemoves(friend, me.username);
    // The saved chat list draws first: no private photo, and the name goes with the first answer.
    await page.goto('/#chats');
    expect((await duringStart(page, privateIn, 12_000)).filter((entry) => entry.includes('photo')), 'removed meanwhile, chat list').toEqual([]);
    expect(await privateIn(), 'the name went too').toEqual([]);
    await page.goto('about:blank');
    await page.goto('/#posts');
    expect(await duringStart(page, privateIn, 12_000), 'removed meanwhile').toEqual([]);

    // The saved copy is gone as well: without any answer about connections nothing private returns.
    await page.waitForTimeout(3_000);
    await page.goto('about:blank');
    await page.route(questions, (route) => route.abort());
    await page.goto('/#posts');
    expect(await duringStart(page, privateIn), 'nothing kept on this device').toEqual([]);
  } finally {
    await context.close();
  }
});

const WRITTEN = 'I can write here';
/**
 * The viewer's browser is in the chat, proven by a message it sends. A command line device made the
 * chat, and only another open device can add this browser; once the connection has ended nobody may,
 * and the share window leaves out a chat this browser can't send in. The friend's page looks for
 * missing devices when it opens.
 */
async function canWrite(viewer: Page, friend: Page, name: RegExp) {
  await expect(async () => {
    await friend.goto('about:blank');
    await friend.goto('/#people');
    await opened(friend);
    await viewer.goto('about:blank');
    await viewer.goto('/#chats');
    await opened(viewer);
    await viewer.locator('.chat-item').filter({ hasText: name }).first().click({ timeout: 20_000 });
    await viewer.getByRole('textbox', { name: 'Message', exact: true }).fill(WRITTEN, { timeout: 10_000 });
    await viewer.getByRole('button', { name: 'Send', exact: true }).click({ timeout: 5_000 });
    await expect(viewer.getByRole('log', { name: 'Messages' }).getByText(/^(Sent|Delivered)$/).first()).toBeVisible({ timeout: 15_000 });
  }).toPass({ timeout: 180_000 });
}

test('removed while the app was closed: no list drawn before the first answer shows the private photo @phone', async ({ page, browser }) => {
  test.setTimeout(480_000);
  const { friend, context, privateIn, words, me, other } = await twoWhoMet(page, browser, true);
  let answer!: () => void;
  const held = new Promise<void>((resolve) => { answer = resolve; });
  try {
    await expect.poll(() => page.evaluate(() => !!navigator.serviceWorker.controller), { timeout: 30_000 }).toBe(true);
    await canWrite(page, friend, new RegExp(`${words['private name']}|${other.username}`));
    await page.goto('about:blank');
    await friendRemoves(friend, me.username);
    await page.route((url) => url.href.startsWith(`${API_URL}/connections`), async (route) => { await held; await route.continue().catch(() => {}); });
    const pictures = async (where: string) => expect.soft((await privateIn()).filter((entry) => !entry.startsWith('private name')), where).toEqual([]);
    // The core answers with the chat list first: from then on the chat goes by the username.
    const names = new RegExp(`${words['private name']}|${other.username}`);
    const row = page.locator('.chat-item').filter({ hasText: names });
    await page.goto('/#chats');
    await expect(row).toBeVisible({ timeout: 30_000 });
    await pictures('chat list');
    // The page is built anew once when the session is back, which closes a search opened before.
    await expect(signedInMarker(page)).toHaveCount(1, { timeout: 30_000 });
    const search = page.getByRole('searchbox', { name: 'Search chats', exact: true }).first();
    await expect(async () => {
      if (!(await search.isVisible())) await page.getByRole('button', { name: 'Search and filter', exact: true }).first().press('Control+f', { timeout: 2_000 });
      await search.fill(WRITTEN, { timeout: 2_000 });
    }).toPass({ timeout: 30_000 });
    await expect(row).toBeVisible();
    await pictures('search');
    await search.fill('');
    for (const place of ['#people', '#posts', '#chats']) {
      await open(page, place);
      await page.waitForTimeout(1_500);
      await pictures(place);
    }
    // Another app's share sheet opens SocialHub anew with the list of chats to send to.
    await page.evaluate(() => {
      const form = document.createElement('form'), url = document.createElement('input');
      Object.assign(form, { action: '/share-target', method: 'POST', enctype: 'multipart/form-data', hidden: true });
      Object.assign(url, { type: 'hidden', name: 'url', value: 'https://example.test/' });
      form.append(url);
      document.body.append(form);
      form.requestSubmit();
    });
    const sheet = page.getByRole('dialog', { name: 'Share to SocialHub' });
    await expect(sheet.getByRole('button', { name: new RegExp(`^(${names.source}), Chat$`) })).toBeVisible({ timeout: 60_000 });
    await pictures('share window');
    await page.keyboard.press('Escape');
    answer();
    for (const place of ['#people', '#posts', '#chats']) {
      await open(page, place);
      await expect.poll(privateIn, { message: `${place}, after the answer`, timeout: 60_000 }).toEqual([]);
    }
  } finally {
    answer();
    await context.close();
  }
});

test('a private photo chosen after the removal stays unseen; connected again, the photo and the name are back @phone', async ({ page, browser }) => {
  test.setTimeout(480_000);
  const { friend, context, profile, places, privateIn, me, connect } = await twoWhoMet(page, browser, true);
  try {
    await open(page, profile);
    await friendRemoves(friend, me.username);
    await expect.poll(privateIn, { timeout: 30_000 }).toEqual([]);
    await friend.goto('about:blank');
    await friend.goto('/#people');
    await opened(friend);
    await friend.getByRole('button', { name: 'Your profile', exact: true }).click();
    await friend.getByRole('region', { name: 'Profile details' }).getByRole('button', { name: 'Change profile pictures' }).click();
    const pictures = friend.getByRole('dialog', { name: 'Profile pictures' });
    await pictures.getByLabel('Choose a private photo').setInputFiles(await plain(friend, COLORS['private photo, new']));
    await pictures.getByRole('button', { name: 'Use this photo' }).click();
    await expect(pictures.getByRole('status')).toContainText('Saved.', { timeout: 60_000 });
    for (const [name, go] of places) {
      await go();
      await page.waitForTimeout(1_500);
      expect.soft(await privateIn(), `${name}, after their new photo`).toEqual([]);
    }
    await page.goto('about:blank');
    await page.goto('/#posts');
    expect.soft(await duringStart(page, privateIn), 'after a reload').toEqual([]);

    connect();
    await open(page, profile);
    await expect.poll(async () => (await privateIn()).join(), { message: 'connected again', timeout: 90_000 }).toMatch(/private background[^]*private name[^]*private photo, new/);
  } finally {
    await context.close();
  }
});

/** Pictures this page still holds in memory: every blob address not given back. */
const watchBlobs = (page: Page) => page.addInitScript(() => {
  const held = new Map<string, Blob>();
  (window as unknown as { held: typeof held }).held = held;
  const create = URL.createObjectURL.bind(URL), revoke = URL.revokeObjectURL.bind(URL);
  URL.createObjectURL = (blob) => {
    const url = create(blob);
    if (blob instanceof Blob) held.set(url, blob);
    return url;
  };
  URL.revokeObjectURL = (url) => {
    held.delete(url);
    revoke(url);
  };
});
/** What of the friend's private side this browser keeps: memory, the opened saved posts, readable storage, caches. */
const kept = (page: Page, words: Record<string, string>) => page.evaluate(async ({ colors, words }) => {
  const found = new Set<string>();
  const look = async (blob: Blob, where: string) => {
    try {
      const bitmap = await createImageBitmap(blob);
      const paint = new OffscreenCanvas(1, 1).getContext('2d')!;
      paint.drawImage(bitmap, bitmap.width >> 1, bitmap.height >> 1, 1, 1, 0, 0, 1, 1);
      const pixel = paint.getImageData(0, 0, 1, 1).data;
      const name = Object.entries(colors).find(([, color]) => color.every((value, i) => Math.abs(value - pixel[i]) < 14))?.[0];
      if (name?.startsWith('private')) found.add(`${name} in ${where}`);
    } catch { /* not a picture */ }
  };
  const read = (text: string, where: string) => { for (const [word, value] of Object.entries(words)) if (text.includes(value)) found.add(`${word} in ${where}`); };
  for (const blob of (window as unknown as { held: Map<string, Blob> }).held.values()) await look(blob, 'memory');
  read(JSON.stringify({ ...localStorage }) + JSON.stringify({ ...sessionStorage }), 'readable storage');
  for (const name of await caches.keys()) {
    const cache = await caches.open(name);
    for (const request of await cache.keys()) await look(await (await cache.match(request))!.blob(), 'browser cache');
  }
  for (const [store, label, where] of [['socialhub-feed-v1', 'socialhub-feed:1', 'saved posts'], ['socialhub-chat-list-v1', 'socialhub-chat-list:2', 'saved chats']]) {
    const name = (await indexedDB.databases()).map(({ name }) => name ?? '').find((name) => name.startsWith(store));
    if (!name) { found.add(`no ${where}`); continue; }
    const db = await new Promise<IDBDatabase>((resolve, reject) => { const ask = indexedDB.open(name); ask.onsuccess = () => resolve(ask.result); ask.onerror = () => reject(ask.error); });
    const get = <T>(store: string, key: string) => new Promise<T>((resolve, reject) => { const ask = db.transaction(store).objectStore(store).get(key); ask.onsuccess = () => resolve(ask.result as T); ask.onerror = () => reject(ask.error); });
    const key = await get<CryptoKey>('keys', 'list'), sealed = await get<{ iv: Uint8Array<ArrayBuffer>; data: ArrayBuffer }>('lists', 'current');
    db.close();
    const text = new TextDecoder().decode(await crypto.subtle.decrypt({ name: 'AES-GCM', iv: sealed.iv, additionalData: new TextEncoder().encode(label) }, key, sealed.data));
    read(text, where);
    const bytes: string[] = [];
    JSON.parse(text, (key, value) => { if (key === '$b') bytes.push(value as string); return value; });
    for (const entry of bytes) await look(new Blob([Uint8Array.from(atob(entry), (c) => c.charCodeAt(0))]), where);
  }
  return [...found].sort();
}, { colors: COLORS, words });

test('the private photo leaves this browser, not only the screen; offline meanwhile, and on a second device @phone', async ({ page, browser }) => {
  test.setTimeout(480_000);
  await watchBlobs(page);
  const { friend, context, profile, privateIn, words, me } = await twoWhoMet(page, browser, true);
  const second = await browser.newContext({ baseURL: 'http://localhost:5188', viewport: { width: 1440, height: 900 } });
  try {
    const other = await second.newPage();
    await watchBlobs(other);
    await logIn(other, me);
    await other.goto('/#posts');
    await opened(other);
    const otherPrivate = async () => (await seen(other, words)).filter((entry) => entry.startsWith('private'));
    await expect.poll(otherPrivate, { timeout: 60_000 }).toContain('private photo in avatar');
    await open(page, profile);
    await expect.poll(async () => (await kept(page, words)).join(), { timeout: 30_000 }).toMatch(/private name in saved chats[^]*private photo in memory[^]*private photo in saved chats[^]*private photo in saved posts/);

    await page.context().setOffline(true);
    await friendRemoves(friend, me.username);
    // The other device hears of it from the server; this one can't yet.
    await expect.poll(otherPrivate, { message: 'second device', timeout: 60_000 }).toEqual([]);
    await expect.poll(() => kept(other, words), { message: 'kept on the second device', timeout: 30_000 }).toEqual([]);
    await page.context().setOffline(false);
    await expect.poll(privateIn, { message: 'online again', timeout: 90_000 }).toEqual([]);
    await expect.poll(() => kept(page, words), { message: 'kept in this browser', timeout: 30_000 }).toEqual([]);
  } finally {
    await second.close();
    await context.close();
  }
});

test('blocked: nothing private of theirs is left @phone', async ({ page, browser }) => {
  test.setTimeout(480_000);
  const { context, places, privateIn } = await twoWhoMet(page, browser, true);
  try {
    await places.find(([name]) => name === 'chat')![1]();
    await page.getByRole('button', { name: 'Chat info' }).click();
    await page.getByRole('button', { name: /^Block / }).click();
    await page.getByRole('dialog', { name: /^Block .*\?$/ }).getByRole('button', { name: 'Block', exact: true }).click();
    await expect(page.getByRole('button', { name: /^Unblock / })).toBeVisible({ timeout: 30_000 });
    await expect.poll(privateIn, { timeout: 30_000 }).toEqual([]);
    for (const [name, go] of places.filter(([name]) => name !== 'message banner')) {
      await go().catch(() => {});
      await page.waitForTimeout(1_500);
      expect.soft(await privateIn(), name).toEqual([]);
    }
    await page.goto('about:blank');
    await page.goto('/#posts');
    expect(await duringStart(page, privateIn), 'after a reload').toEqual([]);
  } finally {
    await context.close();
  }
});

test('their account deleted: nothing private of theirs is left @phone', async ({ page, browser }) => {
  test.setTimeout(480_000);
  const { friend, context, places, privateIn, other } = await twoWhoMet(page, browser, true);
  try {
    await openDeleteAccount(friend);
    const dialog = friend.getByRole('dialog', { name: 'Delete account' });
    await dialog.getByLabel('Type DELETE to confirm').fill('DELETE');
    await dialog.getByRole('button', { name: 'Continue' }).click();
    await dialog.getByRole('radio', { name: 'Code by email' }).check();
    await dialog.getByRole('button', { name: /Send a code to/ }).click();
    const code = () => readdirSync(MAILBOX).filter((file) => file.startsWith('delete-code-'))
      .map((file) => JSON.parse(readFileSync(path.join(MAILBOX, file), 'utf8')) as { email: string; body: string })
      .find(({ email }) => email === other.email)?.body.match(/\b\d{6}\b/)?.[0] ?? '';
    await expect.poll(code).not.toBe('');
    await dialog.getByLabel('Code from the email').fill(code());
    await dialog.getByRole('button', { name: 'Delete account' }).click();
    await expect(friend.getByRole('heading', { name: 'Your account was deleted' })).toBeVisible({ timeout: 30_000 });
    await expect.poll(privateIn, { timeout: 60_000 }).toEqual([]);
    for (const [name, go] of places.filter(([name]) => !['About me', 'message banner'].includes(name))) {
      await go();
      await page.waitForTimeout(1_500);
      expect.soft(await privateIn(), name).toEqual([]);
    }
    await page.goto('about:blank');
    await page.goto('/#posts');
    expect(await duringStart(page, privateIn), 'after a reload').toEqual([]);
  } finally {
    await context.close();
  }
});
