import { inNewLook } from '../refined';
import { test, expect, type Locator, type Page } from '@playwright/test';
import { openSettings as openSettingsGroup } from '../settings';
import { settled } from '../settle';

// Marco, 28 Nov: chats waiting for your reply remind you after a delay (default 2 days,
// settings: other delays or off), unless the chat has a manual reminder. The text names the
// chat or person only. Permission is asked in context only. Web Push wakes a service worker that
// words the notification from local data; iOS Safari (no push for websites) reminds in-app only.
// Demo chats waiting for a reply: Christopher, Friday Makers and Sofia (Lena: you wrote last).

const T0 = new Date(2026, 10, 28, 9, 0);

/** Counts permission prompts; `permission` is what the browser would answer. */
async function fakeNotifications(page: Page, permission: NotificationPermission, answer: NotificationPermission = 'granted') {
  await page.addInitScript(([initial, reply]) => {
    const w = window as unknown as { __asks: number; __notes: { title: string; body?: string }[]; Notification: unknown };
    w.__asks = 0;
    w.__notes = [];
    let current = initial;
    class FakeNotification {
      static get permission() {
        return current;
      }
      static async requestPermission() {
        w.__asks++;
        current = reply;
        return reply;
      }
      onclick: (() => void) | null = null;
      constructor(title: string, options?: { body?: string }) {
        w.__notes.push({ title, body: options?.body });
      }
    }
    w.Notification = FakeNotification;
  }, [permission, answer] as const);
}
const asks = (page: Page) => page.evaluate(() => (window as unknown as { __asks: number }).__asks);
const notes = (page: Page) => page.evaluate(() => (window as unknown as { __notes: { title: string; body?: string }[] }).__notes);

/** The reminder loop has run once (demo chats got the time they were first seen waiting). */
async function ticked(page: Page) {
  await expect
    .poll(() => page.evaluate(async () => !!(((await import(/* @vite-ignore */ String('/src/lib/demo.ts'))) as typeof import('../../src/lib/demo'))).demo.conversations.find((chat) => chat.id === 'christopher')?.waitingStamp))
    .toBe(true);
}

async function openSettings(page: Page) {
  const menu = await openSettingsGroup(page, 'Notifications and reminders');
  return await inNewLook(page) ? menu : page.getByRole('group', { name: 'Reply reminders' });
}
/** The delay: a select, in the refined settings a row that opens the choices in a sheet. */
async function chooseReminder(page: Page, settings: Locator, label: string) {
  if (!await inNewLook(page)) return void await settings.getByLabel('Reply reminders').selectOption({ label });
  await settings.getByTestId('reply-reminders').click();
  const sheet = page.getByRole('dialog', { name: 'Reply reminders' });
  await sheet.getByRole('radio', { name: label, exact: true }).click();
  await expect(sheet).toHaveCount(0);
}
async function expectReminder(page: Page, settings: Locator, value: string, label: string) {
  if (await inNewLook(page)) await expect(settings.getByTestId('reply-reminders')).toContainText(label);
  else await expect(settings.getByLabel('Reply reminders')).toHaveValue(value);
}
/** What the settings say about reminders; the refined ones under the section's "Learn more". */
async function expectNote(page: Page, settings: Locator, note: string) {
  if (!await inNewLook(page)) return void await expect(settings).toContainText(note);
  await settings.getByRole('region', { name: 'Reminders' }).getByTestId('settings-more').click();
  const sheet = page.getByRole('dialog', { name: 'Reminders' });
  await expect(sheet).toContainText(note);
  await page.keyboard.press('Escape');
  await expect(sheet).toHaveCount(0);
}

test('unanswered chats are highlighted and the filter shows only them', async ({ page }) => {
  await page.goto('/chats');
  const item = (name: string) => page.getByRole('button', { name: new RegExp(`^Open conversation with ${name}`) });
  await expect(item('Christopher')).toHaveAccessibleName(/waiting for your reply/);
  await expect(item('Christopher')).toHaveClass(/unanswered/);
  // Unread and unanswered are different marks.
  await expect(item('Lena')).not.toHaveAccessibleName(/waiting for your reply/);
  await expect(item('Lena')).not.toHaveClass(/unanswered/);
  await page.getByRole('button', { name: 'Search and filter', exact: true }).click();
  const panel = page.getByRole('dialog', { name: 'Filter chats', exact: true });
  await panel.getByRole('button', { name: 'Unanswered', exact: true }).or(panel.locator('.choice-pill').filter({ hasText: 'Unanswered' })).click();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
  await expect(page.locator('.filtered-hint')).toContainText('Filtered: Unanswered');
  await expect(item('Lena')).toHaveCount(0);
  await expect(item('Christopher')).toBeVisible();
  await expect(item('Sofia')).toBeVisible();
});

test('permission is asked only in context: never on page load, then when reminders are turned on', async ({ page }) => {
  await fakeNotifications(page, 'default');
  await page.goto('/chats');
  await settled(page);
  await page.waitForTimeout(1500);
  expect(await asks(page)).toBe(0);
  const settings = await openSettings(page);
  await expectNote(page, settings, 'Allow notifications to get reminders in other tabs.');
  expect(await asks(page)).toBe(0);
  await chooseReminder(page, settings, 'After 1 day');
  await expect.poll(() => asks(page)).toBe(1);
});

test('the first manual reminder asks for permission (in context)', async ({ page }) => {
  await fakeNotifications(page, 'default');
  await page.goto('/chats');
  await page.waitForTimeout(1200);
  expect(await asks(page)).toBe(0);
  await page.getByRole('button', { name: /^Open conversation with Lena/ }).click({ button: 'right' }).catch(() => {});
  await page.keyboard.press('Escape');
  await page.evaluate(() => (document.activeElement as HTMLElement | null)?.blur());
  // The ⋯ / swipe paths open the same dialog; the chip-less row uses the menu here.
  const more = page.getByRole('button', { name: 'More actions for Lena' });
  if (await more.isVisible().catch(() => false)) await more.click();
  else await page.getByRole('button', { name: /^Open conversation with Lena/ }).click({ button: 'right' });
  await page.getByRole('menuitem', { name: 'Remind…' }).click();
  await page.getByRole('dialog', { name: 'Remind me about Lena' }).getByRole('button', { name: 'In 1 hour' }).click();
  await expect.poll(() => asks(page)).toBe(1);
});

test('a waiting chat reminds once after the delay, by name only; off stops it', async ({ page }) => {
  await page.clock.install({ time: T0 });
  await fakeNotifications(page, 'granted');
  await page.goto('/chats');
  await ticked(page);
  const settings = await openSettings(page);
  await expectReminder(page, settings, '2880', 'After 2 days');
  await chooseReminder(page, settings, 'After 1 hour');
  await page.keyboard.press('Escape');
  await page.clock.fastForward('59:00');
  expect(await notes(page)).toEqual([]);
  await page.clock.fastForward('02:00');
  await expect.poll(() => notes(page)).toEqual([
    { title: 'Waiting for your reply', body: 'Christopher, Friday Makers and 1 more are waiting for your reply' },
  ]);
  // Never the message text.
  expect(JSON.stringify(await notes(page))).not.toMatch(/xHain|cake|supper/);
  // Once per wait.
  await page.clock.fastForward('03:00:00');
  expect(await notes(page)).toHaveLength(1);

  // Off: a new wait (Lena writes) is not reminded.
  await page.reload();
  const again = await openSettings(page);
  await expectReminder(page, again, '60', 'After 1 hour');
  await chooseReminder(page, again, 'Off');
  await expectNote(page, again, 'No reminders for chats waiting for your reply.');
  await page.evaluate(async () => {
    const { demo } = ((await import(/* @vite-ignore */ String('/src/lib/demo.ts'))) as typeof import('../../src/lib/demo'));
    demo.conversations.find((chat) => chat.id === 'lena')!.messages.push({ id: 'n1', authorId: 'lena', text: 'Are you around?', time: 'now', sentAt: new Date().toISOString() });
  });
  await page.clock.fastForward('05:00:00');
  expect(await notes(page)).toEqual([]);
});

test('a chat with a manual reminder gets that reminder, not a reply reminder', async ({ page }) => {
  await page.clock.install({ time: T0 });
  await fakeNotifications(page, 'granted');
  await page.goto('/chats');
  await ticked(page);
  const settings = await openSettings(page);
  await chooseReminder(page, settings, 'After 1 hour');
  await page.keyboard.press('Escape');
  for (const id of ['makers', 'sofia']) {
    await page.evaluate(async (chatId) => {
      const { demo } = ((await import(/* @vite-ignore */ String('/src/lib/demo.ts'))) as typeof import('../../src/lib/demo'));
      demo.conversations.find((chat) => chat.id === chatId)!.reminder = new Date(Date.now() + 3 * 3600_000).toISOString();
    }, id);
  }
  await page.clock.fastForward('01:01:00');
  await expect.poll(() => notes(page)).toEqual([{ title: 'Waiting for your reply', body: 'Chat with Christopher is waiting for your reply' }]);
  await page.clock.fastForward('02:00:00');
  await expect.poll(() => notes(page)).toEqual([
    { title: 'Waiting for your reply', body: 'Chat with Christopher is waiting for your reply' },
    { title: 'Reminder: Friday Makers', body: 'Time to follow up.' },
    { title: 'Reminder: Sofia', body: 'Time to follow up.' },
  ]);
});

test.describe('iPhone Safari (no Web Push for websites)', () => {
  test.use({ userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1' });
  test('settings explain reminders show only while open; they still show in-app', async ({ page }) => {
    await page.clock.install({ time: T0 });
    await page.addInitScript(() => {
      delete (window as unknown as { PushManager?: unknown }).PushManager;
      delete (window as unknown as { Notification?: unknown }).Notification;
    });
    await page.goto('/chats');
    await ticked(page);
    const settings = await openSettings(page);
    await expectNote(page, settings, 'On iPhone and iPad, Safari shows reminders only while SocialHub is open. The SocialHub app reminds you even when it’s closed.');
    await expect(settings.getByRole('button', { name: 'Allow notifications' })).toHaveCount(0);
    await chooseReminder(page, settings, 'After 1 hour');
    await page.keyboard.press('Escape');
    await page.clock.fastForward('01:01:00');
    await expect(page.getByRole('status').filter({ hasText: 'Christopher, Friday Makers and 1 more are waiting for your reply' })).toBeVisible();
  });
});
