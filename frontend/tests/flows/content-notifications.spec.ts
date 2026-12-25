import { test, expect, type BrowserContext, type Locator, type Page } from '@playwright/test';
import { openSettings } from '../settings';

// Content notifications (docs/specs/push-notifications.md "Content notifications"): another
// device seals a short preview to this browser's notification key; the service worker opens it
// and words the notification, or words it generically. Pushes are delivered through Chrome
// DevTools (no push service); the server and core side are tested in the Rust crates.
test.use({ channel: 'chromium', permissions: ['notifications'] });

async function worker(context: BrowserContext, page: Page) {
  const cdp = await context.newCDPSession(page);
  const registrations: { registrationId: string; scopeURL: string }[] = [];
  cdp.on('ServiceWorker.workerRegistrationUpdated', ({ registrations: list }) => registrations.push(...list));
  await cdp.send('ServiceWorker.enable');
  const origin = new URL(page.url()).origin;
  await expect.poll(() => registrations.some((r) => r.scopeURL === `${origin}/`)).toBe(true);
  const { registrationId } = registrations.find((r) => r.scopeURL === `${origin}/`)!;
  return (data: unknown) => cdp.send('ServiceWorker.deliverPushMessage', { origin, registrationId, data: JSON.stringify(data) });
}
const shown = (page: Page) =>
  page.evaluate(async () => (await (await navigator.serviceWorker.ready).getNotifications()).map((n) => ({ title: n.title, body: n.body, tag: n.tag, href: n.data?.href })));
const clearShown = (page: Page) =>
  page.evaluate(async () => {
    for (const n of await (await navigator.serviceWorker.ready).getNotifications()) n.close();
  });

/** This browser's notification key (made like the app does) and a preview sealed to it. */
async function sealer(page: Page) {
  await page.addScriptTag({ url: '/notification-seal.js' });
  return (preview: object) =>
    page.evaluate(async (plain) => {
      const { notificationKey } = (await import(/* @vite-ignore */ String('/src/lib/web-push.ts'))) as typeof import('../../src/lib/web-push');
      const pub = (await notificationKey())!;
      const lib = (window as unknown as { SocialHubNotify: { seal(pub: Uint8Array, text: string): Promise<string>; fromB64url(t: string): Uint8Array } }).SocialHubNotify;
      return lib.seal(lib.fromB64url(pub), JSON.stringify(plain));
    }, preview);
}

test('closed: messages, likes, comments and calls are worded from the sealed preview, or generically', async ({ page, context }) => {
  await page.goto('/chats');
  await page.evaluate(async () => {
    await navigator.serviceWorker.register('/reminder-sw.js', { scope: '/' });
    await navigator.serviceWorker.ready;
  });
  const seal = await sealer(page);
  const direct = await seal({ v: 1, from: 'Anna', group: null, text: 'See you at 7?', post: null });
  const group = await seal({ v: 1, from: 'Anna', group: 'Climbing crew', text: 'Who brings the rope?', post: null });
  const like = await seal({ v: 1, from: 'Anna', group: null, text: null, post: null });
  const comment = await seal({ v: 1, from: 'Chris', group: null, text: 'Lovely view!', post: null });
  const caller = await seal({ v: 1, from: 'Ben', group: null, text: null, post: null });
  // The private key stays non-extractable in IndexedDB.
  expect(await page.evaluate(() => new Promise<boolean>((resolve) => {
    const open = indexedDB.open('socialhub-notify', 1);
    open.onsuccess = () => {
      const get = open.result.transaction('kv').objectStore('kv').get('device');
      get.onsuccess = () => resolve(get.result.privateKey.extractable);
    };
  }))).toBe(false);
  const push = await worker(context, page);
  const chat = '0f8a3c1e-2b4d-4e6f-8a9b-1c2d3e4f5a6b';
  const call = '1f8a3c1e-2b4d-4e6f-8a9b-1c2d3e4f5a6b';

  await page.goto('about:blank');
  await push({ v: 1, message: { chat, message_id: "older-123", group: false, sealed: direct } });
  await push({ v: 1, message: { chat, group: true, sealed: group } });
  await push({ v: 1, like: { post: 'post-1', count: 4, sealed: like } });
  await push({ v: 1, comment: { post: 'post-1', comment: 'comment-1', sealed: comment } });
  await push({ v: 1, call: { id: call, chat, media: 'video', state: 'ringing', sealed: caller } });
  await page.goto('/chats');
  await expect.poll(() => shown(page)).toEqual(expect.arrayContaining([
    expect.objectContaining({ title: 'Anna', body: 'See you at 7?', href: `/chats?panel=chat:${chat}&message=older-123#chats` }),
    expect.objectContaining({ title: 'Climbing crew', body: 'Anna: Who brings the rope?' }),
    expect.objectContaining({ title: 'Anna and 3 others liked your post', tag: 'like-post-1' }),
    expect.objectContaining({ title: 'Chris commented on your post', body: 'Lovely view!' }),
    expect.objectContaining({ title: 'Ben is calling', tag: `call-${call}` }),
  ]));

  // A later like on the same post replaces the earlier one; a missed call replaces the ringing.
  await clearShown(page);
  await page.goto('about:blank');
  await push({ v: 1, like: { post: 'post-1', count: 1, sealed: like } });
  await push({ v: 1, like: { post: 'post-1', count: 2, sealed: like } });
  await push({ v: 1, call: { id: call, chat, media: 'video', state: 'missed', sealed: caller } });
  await page.goto('/chats');
  await expect.poll(() => shown(page)).toEqual(expect.arrayContaining([
    expect.objectContaining({ title: 'Anna and 1 other liked your post' }),
    expect.objectContaining({ title: 'Missed video call from Ben' }),
  ]));
  expect((await shown(page)).filter((n) => n.tag === 'like-post-1')).toHaveLength(1);

  // Signed out (no key) or not sealed to this browser: generic wording, never dropped.
  await clearShown(page);
  await page.evaluate(async () => {
    const { clearNotificationKey } = (await import(/* @vite-ignore */ String('/src/lib/web-push.ts'))) as typeof import('../../src/lib/web-push');
    await clearNotificationKey();
  });
  await page.goto('about:blank');
  await push({ v: 1, message: { chat, group: false, sealed: direct } });
  await push({ v: 1, message: { chat, group: true } });
  await push({ v: 1, like: { post: 'post-2', count: 1 } });
  await push({ v: 1, comment: { post: 'post-2', comment: 'comment-2', sealed: 'not-a-preview' } });
  await page.goto('/chats');
  await expect.poll(() => shown(page)).toEqual(expect.arrayContaining([
    expect.objectContaining({ title: 'New message' }),
    expect.objectContaining({ title: 'New message in a group' }),
    expect.objectContaining({ title: 'Someone liked your post' }),
    expect.objectContaining({ title: 'New comment on your post' }),
  ]));
});

test('open: a message push shows no system notification while SocialHub is visible', async ({ page, context }) => {
  await page.goto('/chats');
  await page.evaluate(async () => {
    await navigator.serviceWorker.register('/reminder-sw.js', { scope: '/' });
    await navigator.serviceWorker.ready;
  });
  await page.reload();
  const push = await worker(context, page);
  await page.evaluate(() => {
    const w = window as unknown as { __messages: string[] };
    w.__messages = [];
    navigator.serviceWorker.addEventListener('message', (event) => {
      if (event.data?.type === 'socialhub-message') w.__messages.push(event.data.chat);
    });
  });
  await push({ v: 1, message: { chat: 'chat-1', group: false } });
  // The page is told (its poll shows the in-app banner, not for the chat that is open).
  await expect.poll(() => page.evaluate(() => (window as unknown as { __messages: string[] }).__messages)).toEqual(['chat-1']);
  await page.waitForTimeout(500);
  expect(await shown(page)).toEqual([]);
});

const types = (menu: Locator) => menu.getByRole('group', { name: 'Notify me about' }).or(menu.getByRole('region', { name: 'Notify me about' }));
test('settings: the five notification switches stay as set (demo, this browser)', async ({ page }) => {
  await page.goto('/');
  const menu = await openSettings(page, 'Notifications and reminders');
  const group = types(menu);
  for (const name of ['New messages', 'Group messages', 'Calls', 'Likes', 'Comments']) {
    await expect(group.getByRole('switch', { name })).toBeChecked();
  }
  await group.getByRole('switch', { name: 'Likes' }).click();
  await group.getByRole('switch', { name: 'Group messages' }).click();
  await expect(group.getByRole('switch', { name: 'Likes' })).not.toBeChecked();
  await page.reload();
  const again = types(await openSettings(page, 'Notifications and reminders'));
  await expect(again.getByRole('switch', { name: 'Likes' })).not.toBeChecked();
  await expect(again.getByRole('switch', { name: 'Group messages' })).not.toBeChecked();
  await expect(again.getByRole('switch', { name: 'New messages' })).toBeChecked();
  await expect(again.getByRole('switch', { name: 'Comments' })).toBeChecked();
});
