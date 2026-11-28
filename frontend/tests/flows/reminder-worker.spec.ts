import { test, expect, type BrowserContext, type Page } from '@playwright/test';

// Marco, 28 Nov: the server's Web Push is content-free (random ids only); the service worker
// words the notification from data on this device (an encrypted snapshot), or generically.
// Service worker tests run in full Chromium: the headless shell reports notification
// permission as denied even when granted. Pushes are delivered through Chrome DevTools, so no
// push service is involved; the server side (encryption, VAPID, content-free payload) is tested
// in crates/socialhub-server/tests/reminders.rs.
test.use({ channel: 'chromium', permissions: ['notifications'] });

/** The reminder loop has run once. */
async function ticked(page: Page) {
  await expect
    .poll(() => page.evaluate(async () => !!(((await import(/* @vite-ignore */ String('/src/lib/demo.ts'))) as typeof import('../../src/lib/demo'))).demo.conversations.find((chat) => chat.id === 'christopher')?.waitingStamp))
    .toBe(true);
}

/** Chrome DevTools access to the page's service worker registration. */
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
  page.evaluate(async () => (await (await navigator.serviceWorker.ready).getNotifications()).map((n) => ({ title: n.title, body: n.body })));
const register = (page: Page) =>
  page.evaluate(async () => {
    await navigator.serviceWorker.register('/reminder-sw.js', { scope: '/' });
    await navigator.serviceWorker.ready;
  });

test('closed: the worker words a content-free push from local data, or generically', async ({ page, context }) => {
  await page.goto('/chats');
  await register(page);
  await page.evaluate(async () => {
    const { writeSnapshot } = ((await import(/* @vite-ignore */ String('/src/lib/web-push.ts'))) as typeof import('../../src/lib/web-push'));
    await writeSnapshot({ chats: { 'c-1': { title: 'Christopher' }, 'c-2': { title: 'Anthony' } }, wakes: { 'w-1': 'c-1' } });
  });
  // The snapshot is not plain text in IndexedDB.
  const stored = await page.evaluate(
    () =>
      new Promise<string>((resolve) => {
        const open = indexedDB.open('socialhub-reminders', 1);
        open.onsuccess = () => {
          const get = open.result.transaction('kv').objectStore('kv').get('snapshot');
          get.onsuccess = () => resolve(JSON.stringify(get.result));
        };
      }),
  );
  expect(stored).toContain('sealed');
  expect(stored).not.toContain('Christopher');
  const push = await worker(context, page);

  // No SocialHub page open: the worker shows the notifications.
  await page.goto('about:blank');
  await push({ v: 1, reply: ['c-1', 'c-2'], remind: ['w-1'] });
  await page.goto('/chats');
  await expect.poll(() => shown(page)).toEqual(
    expect.arrayContaining([
      { title: 'Waiting for your reply', body: 'Christopher and Anthony are waiting for your reply' },
      { title: 'Reminder: Christopher', body: 'Time to follow up.' },
    ]),
  );

  // Without local data (signed out, or another browser): generic wording.
  await page.evaluate(async () => {
    for (const n of await (await navigator.serviceWorker.ready).getNotifications()) n.close();
    const { clearSnapshot } = ((await import(/* @vite-ignore */ String('/src/lib/web-push.ts'))) as typeof import('../../src/lib/web-push'));
    await clearSnapshot();
  });
  await page.goto('about:blank');
  await push({ v: 1, reply: ['c-9'], remind: ['w-9'] });
  await page.goto('/chats');
  await expect.poll(() => shown(page)).toHaveLength(2);
  expect(await shown(page)).toEqual(
    expect.arrayContaining([
      { title: 'Waiting for your reply', body: 'A chat is waiting for your reply' },
      { title: 'Chat reminder', body: 'You asked to be reminded about a chat.' },
    ]),
  );
});

test('open: a push becomes one reminder from the page, none from the worker', async ({ page, context }) => {
  await page.addInitScript(() => {
    const w = window as unknown as { __notes: string[]; Notification: typeof Notification };
    w.__notes = [];
    w.Notification = new Proxy(w.Notification, {
      construct(target, args: [string, NotificationOptions?]) {
        w.__notes.push(`${args[0]} | ${args[1]?.body ?? ''}`);
        return new target(...args);
      },
    });
  });
  await page.goto('/chats');
  await register(page);
  await page.reload();
  await ticked(page);
  const push = await worker(context, page);
  await push({ v: 1, reply: ['christopher'], remind: [] });
  const pageNotes = () => page.evaluate(() => (window as unknown as { __notes: string[] }).__notes);
  await expect.poll(pageNotes).toEqual(['Waiting for your reply | Chat with Christopher is waiting for your reply']);
  expect(await shown(page)).toEqual([]);
  // The same push again (the wait was already reminded about) shows nothing new.
  await push({ v: 1, reply: ['christopher'], remind: [] });
  await page.waitForTimeout(1000);
  expect(await pageNotes()).toHaveLength(1);
});
