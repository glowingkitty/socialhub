import { test, expect, type Page } from '@playwright/test';

// Owner request, 6 Dec 2026 (docs/specs/notification-permission.md): notifications are asked for
// at the first moment they obviously matter (first message, first post, first event), never on
// load and never twice for one kind; after "Not now" the chat list shows a small banner.
// Headless browsers can't grant: a stand-in Notification answers "default" or "denied".
// Decisions: unit spec notification-ask.spec.ts (vectors shared with the Apple kit).

const ASK_KEY = 'socialhub.notificationAsk.v1';

async function stubNotifications(page: Page, permission: NotificationPermission, state?: object) {
  await page.addInitScript(([initial, key, saved]) => {
    // Test builds keep the cards away unless a spec turns them on (lib/notification-ask-flow.ts).
    localStorage.setItem('socialhub-test-notification-ask', '1');
    if (saved && !localStorage.getItem(key)) localStorage.setItem(key, saved);
    const w = window as unknown as { __asks: number; Notification: unknown };
    w.__asks = 0;
    // The browser remembers the answer across reloads, like a real one.
    class FakeNotification {
      static get permission() {
        return sessionStorage.getItem('fake-permission') ?? initial;
      }
      static async requestPermission() {
        w.__asks++;
        sessionStorage.setItem('fake-permission', 'denied');
        return 'denied';
      }
      onclick: (() => void) | null = null;
    }
    w.Notification = FakeNotification;
  }, [permission, ASK_KEY, state ? JSON.stringify(state) : ''] as const);
}

const card = (page: Page) => page.locator('[data-component="NotificationAskCard"]');
const banner = (page: Page) => page.getByRole('region', { name: 'Notifications are off' });
const saved = (page: Page) => page.evaluate((key) => JSON.parse(localStorage.getItem(key) ?? 'null'), ASK_KEY);

/** A new chat with someone you haven't written to yet (no messages: opening it asks nothing). */
async function startChatWithMarco(page: Page) {
  await page.getByRole('button', { name: 'Start a new chat' }).click();
  await page.getByRole('dialog', { name: 'Say hello to someone' }).getByRole('button', { name: /^Marco/ }).click();
  await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible();
}

async function sendMessage(page: Page, text: string) {
  await page.getByRole('textbox', { name: 'Message', exact: true }).fill(text);
  await page.getByRole('button', { name: 'Send', exact: true }).click();
}

async function publishPost(page: Page, text: string) {
  const composer = page.getByRole('form', { name: 'Create a post' });
  await composer.getByRole('textbox', { name: 'Your post' }).fill(text);
  await composer.getByRole('button', { name: 'Post', exact: true }).click();
  await expect(page.locator('#main-content [data-pinned-post]')).toContainText(text);
}

test('first message: explanation card with the chat name; Not now; banner; one reminder for posts', async ({ page }) => {
  await stubNotifications(page, 'default');
  await page.goto('/#chats');
  await expect(page.getByRole('button', { name: 'Start a new chat' })).toBeVisible();
  // Never on load.
  await expect(card(page)).toHaveCount(0);
  await expect(banner(page)).toHaveCount(0);

  await startChatWithMarco(page);
  await expect(card(page)).toHaveCount(0);
  await sendMessage(page, 'Hi Marco!');
  const explain = page.getByRole('dialog', { name: /^Get notified when Marco.* replies$/ });
  await expect(explain).toBeVisible();
  await expect(explain).toContainText('Previews stay end-to-end encrypted.');
  await expect(explain.getByRole('button', { name: 'Turn on notifications' })).toBeVisible();
  await explain.getByRole('button', { name: 'Not now' }).click();
  await expect(card(page)).toHaveCount(0);
  expect(await saved(page)).toEqual({ asked: true, reminded: ['message'], bannerClosed: false });
  // "Not now" never showed the browser's prompt.
  expect(await page.evaluate(() => (window as unknown as { __asks: number }).__asks)).toBe(0);

  // Another message in another chat: the message kind had its card.
  await page.goto('/chats');
  await expect(banner(page)).toBeVisible();
  await expect(banner(page)).toContainText('Notifications are off. You won’t hear about new messages.');
  await page.getByRole('button', { name: /^Open conversation with Lena/ }).click();
  await expect(page.getByRole('textbox', { name: 'Message', exact: true })).toBeVisible();
  await expect(card(page)).toHaveCount(0);

  // The first post: the reminder card once, with the prompt (never shown yet).
  await page.goto('/#posts');
  await publishPost(page, 'A first post for the notification card');
  const remind = page.getByRole('dialog', { name: 'Get notified when someone comments' });
  await expect(remind).toBeVisible();
  await expect(remind).toContainText('Notifications are off for SocialHub.');
  await remind.getByRole('button', { name: 'Not now' }).click();
  await expect(card(page)).toHaveCount(0);
  await publishPost(page, 'A second post asks nothing');
  await expect(card(page)).toHaveCount(0);
  expect(await saved(page)).toEqual({ asked: true, reminded: ['message', 'post'], bannerClosed: false });
});

test('Turn on notifications shows the browser prompt; Escape is Not now', async ({ page }) => {
  await stubNotifications(page, 'default');
  await page.goto('/chats');
  // Opening a chat that shows someone else's message is a message moment too.
  await page.getByRole('button', { name: /^Open conversation with Lena/ }).click();
  const explain = page.getByRole('dialog', { name: /^Get notified when Lena.* replies$/ });
  await expect(explain).toBeVisible();
  await explain.getByRole('button', { name: 'Turn on notifications' }).click();
  await expect(card(page)).toHaveCount(0);
  await expect.poll(() => page.evaluate(() => (window as unknown as { __asks: number }).__asks)).toBe(1);

  // Blocked now: the post's reminder card offers Settings; Escape dismisses it.
  await page.goto('/#posts');
  await publishPost(page, 'Escape closes the card');
  const remind = page.getByRole('dialog', { name: 'Get notified when someone comments' });
  await expect(remind.getByRole('button', { name: 'Turn on in Settings' })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(card(page)).toHaveCount(0);
});

test('blocked in the browser: "Turn on in Settings" opens Notifications and reminders', async ({ page }) => {
  await stubNotifications(page, 'denied');
  await page.goto('/#chats');
  await startChatWithMarco(page);
  await sendMessage(page, 'Hello again');
  const explain = page.getByRole('dialog', { name: /^Get notified when Marco.* replies$/ });
  await explain.getByRole('button', { name: 'Turn on in Settings' }).click();
  const menu = page.getByRole('dialog', { name: 'Settings' });
  await expect(menu.getByRole('group', { name: /^Notifications( and reminders)?$/ })).toBeVisible();
  await expect(menu.locator('[data-notification-help]')).toContainText(/allow (Notifications|them in the site settings)/i);
  expect(await page.evaluate(() => (window as unknown as { __asks: number }).__asks)).toBe(0);
});

test('closing the Chats banner keeps it closed after a reload', async ({ page }) => {
  await stubNotifications(page, 'default', { asked: true, reminded: ['message'], bannerClosed: false });
  await page.goto('/chats');
  await expect(banner(page)).toBeVisible();
  await banner(page).getByRole('button', { name: 'Close notification banner' }).click();
  await expect(banner(page)).toHaveCount(0);
  await page.reload();
  await expect(page.getByRole('button', { name: /^Open conversation with Lena/ })).toBeVisible();
  await expect(banner(page)).toHaveCount(0);
  expect(await saved(page)).toEqual({ asked: true, reminded: ['message'], bannerClosed: true });
});
