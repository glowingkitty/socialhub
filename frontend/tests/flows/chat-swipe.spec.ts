import { test, expect, type Locator, type Page } from '@playwright/test';
import { settled } from '../settle';

// Chat list swipe actions (like Signal/Telegram): swipe right reveals Unread → Pin →
// Remind, swipe left Archive → Delete → Mute; a full swipe past the lock-in point marks
// unread (right) or archives (left). Desktop: a hover "⋯" and a right-click menu.

const row = (page: Page, id: string) => page.locator(`.chat-swipe-row[data-chat-id="${id}"]`);
const item = (page: Page, id: string) => row(page, id).locator('.chat-item');
const stored = (page: Page) => page.evaluate(() => JSON.parse((globalThis as any).__shStored('socialhub-ui-demo-v1') ?? '{"conversations":[]}'));

/** A pointer drag across a row (mouse pointer events; touch moves the same way). */
async function drag(page: Page, target: Locator, dx: number, { release = true, dy = 0 } = {}) {
  const box = (await target.boundingBox())!;
  // (Left drags start clear of the hover ⋯ button at the right edge.)
  const startX = dx > 0 ? box.x + 30 : box.x + box.width - 140;
  const y = box.y + box.height / 2;
  await page.mouse.move(startX, y);
  await page.mouse.down();
  const steps = 14;
  for (let step = 1; step <= steps; step++) await page.mouse.move(startX + (dx * step) / steps, y + (dy * step) / steps);
  if (release) await page.mouse.up();
}
/** Far enough across a row for the lock-in point, however wide the list draws it. */
const past = async (page: Page, id: string) => Math.max(330, Math.round((await row(page, id).boundingBox())!.width * 0.7));
/** Which action buttons are uncovered by the sliding row, in order. */
const uncovered = (page: Page, id: string) =>
  row(page, id).evaluate((node) => {
    const content = node.querySelector('.swipe-content')!.getBoundingClientRect();
    const side = node.getAttribute('data-side');
    if (!side) return [];
    return [...node.querySelectorAll<HTMLElement>(`.swipe-actions.${side} .swipe-action`)]
      .filter((button) => {
        const box = button.getBoundingClientRect();
        return side === 'start' ? box.left + 10 < content.left : box.right - 10 > content.right;
      })
      .map((button) => button.querySelector('span')!.textContent);
  });

async function openChats(page: Page) {
  await page.goto('/#chats');
  await expect(row(page, 'christopher')).toBeVisible();
}

test('swipe right reveals Unread, then Pin, then Remind; swipe left Archive, Delete, Mute', async ({ page }) => {
  await openChats(page);
  const width = (await row(page, 'lena').boundingBox())!.width;
  for (const [dx, expected] of [[60, ['Unread']], [130, ['Unread', 'Pin']], [215, ['Unread', 'Pin', 'Remind']]] as const) {
    await drag(page, row(page, 'lena'), dx, { release: false });
    expect(await uncovered(page, 'lena')).toEqual(expected);
    await page.mouse.up();
    await page.mouse.click(10, 10);
    await expect(row(page, 'lena')).not.toHaveAttribute('data-open', 'true');
  }
  for (const [dx, expected] of [[-60, ['Archive']], [-130, ['Archive', 'Delete']], [-215, ['Archive', 'Delete', 'Mute']]] as const) {
    await drag(page, row(page, 'lena'), dx, { release: false });
    expect(await uncovered(page, 'lena')).toEqual(expected);
    await page.mouse.up();
    await page.mouse.click(10, 10);
  }
  expect(width).toBeGreaterThan(200);
});

test('partial release snaps open with tappable buttons; only one row is open; a tap elsewhere closes', async ({ page }) => {
  await openChats(page);
  await drag(page, row(page, 'lena'), 120);
  await expect(row(page, 'lena')).toHaveAttribute('data-open', 'true');
  await settled(page);
  // Opening another row closes the first.
  await drag(page, row(page, 'christopher'), -120);
  await expect(row(page, 'christopher')).toHaveAttribute('data-open', 'true');
  await expect(row(page, 'lena')).not.toHaveAttribute('data-open', 'true');
  await page.mouse.click(10, 10);
  await expect(row(page, 'christopher')).not.toHaveAttribute('data-open', 'true');
  // A revealed button works: pin Lena, who moves to the top with a pin mark.
  await drag(page, row(page, 'lena'), 120);
  await settled(page);
  await row(page, 'lena').getByRole('button', { name: 'Pin', exact: true }).click();
  await expect(page.locator('.chat-swipe-row').first()).toHaveAttribute('data-chat-id', 'lena');
  await expect(item(page, 'lena')).toHaveAccessibleName(/pinned/);
  expect((await stored(page)).conversations.find((chat: { id: string }) => chat.id === 'lena').pinned).toBe(true);
});

test('full swipe right toggles unread; full swipe left archives with Undo', async ({ page }) => {
  await openChats(page);
  await expect(item(page, 'christopher')).toHaveAccessibleName(/unread messages/);
  // Past the lock-in point the Unread button fills the row, and release marks it read.
  const far = await past(page, 'christopher');
  await drag(page, row(page, 'christopher'), far, { release: false });
  await expect(row(page, 'christopher')).toHaveAttribute('data-armed', 'true');
  await page.mouse.up();
  await expect(item(page, 'christopher')).not.toHaveAccessibleName(/unread/);
  await expect(row(page, 'christopher')).not.toHaveAttribute('data-open', 'true');
  await drag(page, row(page, 'christopher'), far);
  await expect(item(page, 'christopher')).toHaveAccessibleName(/1 unread message/);
  // Full swipe left: archived, with "Chat archived · Undo".
  await drag(page, row(page, 'lena'), -(await past(page, 'lena')), { release: false });
  await expect(row(page, 'lena')).toHaveAttribute('data-armed', 'true');
  await page.mouse.up();
  await expect(row(page, 'lena')).toHaveCount(0);
  const toast = page.getByRole('status').filter({ hasText: 'Chat archived' });
  await expect(toast).toBeVisible();
  await toast.getByRole('button', { name: 'Undo' }).click();
  await expect(row(page, 'lena')).toBeVisible();
  // Archived chats live behind an entry at the top of the list, and can be unarchived.
  await drag(page, row(page, 'lena'), -(await past(page, 'lena')));
  await page.getByRole('button', { name: /Archived chats/ }).click();
  await expect(row(page, 'lena')).toBeVisible();
  await expect(row(page, 'christopher')).toHaveCount(0);
  await drag(page, row(page, 'lena'), -120);
  await settled(page);
  await row(page, 'lena').getByRole('button', { name: 'Unarchive' }).click();
  await page.getByRole('button', { name: '‹ Chats' }).click();
  await expect(row(page, 'lena')).toBeVisible();
  await expect(page.getByRole('button', { name: /Archived chats/ })).toHaveCount(0);
});

test('delete asks first; mute offers durations and marks the row', async ({ page }) => {
  await openChats(page);
  await drag(page, row(page, 'lena'), -130);
  await settled(page);
  await row(page, 'lena').getByRole('button', { name: 'Delete', exact: true }).click();
  const confirm = page.getByRole('dialog', { name: 'Delete chat with Lena?' });
  await expect(confirm).toBeVisible();
  await confirm.getByRole('button', { name: 'Cancel' }).click();
  await expect(row(page, 'lena')).toBeVisible();
  await drag(page, row(page, 'lena'), -130);
  await settled(page);
  await row(page, 'lena').getByRole('button', { name: 'Delete', exact: true }).click();
  await page.getByRole('dialog', { name: 'Delete chat with Lena?' }).getByRole('button', { name: 'Delete' }).click();
  await expect(row(page, 'lena')).toHaveCount(0);
  // Mute: 1 hour, 8 hours, 1 week or Always; the row shows it.
  await drag(page, row(page, 'christopher'), -230);
  await settled(page);
  await row(page, 'christopher').getByRole('button', { name: 'Mute', exact: true }).click();
  const mute = page.getByRole('dialog', { name: 'Mute Christopher' });
  await expect(mute.getByRole('button')).toHaveText(['1 hour', '8 hours', '1 week', 'Always', 'Cancel']);
  await mute.getByRole('button', { name: '8 hours' }).click();
  await expect(item(page, 'christopher')).toHaveAccessibleName(/muted/);
  await expect(item(page, 'christopher').locator('.row-flag.muted')).toBeVisible();
});

test('vertical drags never swipe (axis lock)', async ({ page }) => {
  await openChats(page);
  await drag(page, row(page, 'christopher'), 12, { dy: 80 });
  await expect(row(page, 'christopher')).not.toHaveAttribute('data-open', 'true');
  expect(await row(page, 'christopher').locator('.swipe-content').evaluate((node) => (node as HTMLElement).style.transform)).toBe('');
});

test('a reminder fires as a notification when due; the row shows it until then', async ({ page }) => {
  await page.clock.install({ time: new Date(2026, 10, 23, 15, 0) });
  await page.addInitScript(() => {
    const shown: string[] = [];
    (window as unknown as { __notes: string[] }).__notes = shown;
    class FakeNotification {
      static permission = 'granted';
      static requestPermission = async () => 'granted';
      onclick: (() => void) | null = null;
      constructor(title: string) {
        shown.push(title);
      }
    }
    (window as unknown as { Notification: unknown }).Notification = FakeNotification;
  });
  await openChats(page);
  await drag(page, row(page, 'lena'), 230);
  await settled(page);
  await row(page, 'lena').getByRole('button', { name: 'Set a reminder' }).click();
  const picker = page.getByRole('dialog', { name: 'Remind me about Lena' });
  await expect(picker.getByRole('button')).toContainText(['In 1 hour', 'This evening', 'Tomorrow morning', 'Next week']);
  await expect(picker.getByLabel('Custom date and time')).toBeVisible();
  await picker.getByRole('button', { name: 'In 1 hour' }).click();
  const chip = row(page, 'lena').getByRole('button', { name: /^Reminder Today 16:00/ });
  await expect(chip).toBeVisible();
  await page.clock.fastForward('30:00');
  expect(await page.evaluate(() => (window as unknown as { __notes: string[] }).__notes)).toEqual([]);
  await page.clock.fastForward('31:00');
  await expect.poll(() => page.evaluate(() => (window as unknown as { __notes: string[] }).__notes)).toEqual(['Reminder: Lena']);
  await expect(chip).toHaveCount(0);
});

test('without notification permission a due reminder shows a toast; the chip edits or cancels', async ({ page }) => {
  await page.clock.install({ time: new Date(2026, 10, 23, 15, 0) });
  await page.addInitScript(() => {
    (window as unknown as { Notification: unknown }).Notification = class {
      static permission = 'denied';
      static requestPermission = async () => 'denied';
    };
  });
  await openChats(page);
  await drag(page, row(page, 'lena'), 230);
  await settled(page);
  await row(page, 'lena').getByRole('button', { name: 'Set a reminder' }).click();
  await page.getByRole('dialog', { name: 'Remind me about Lena' }).getByRole('button', { name: 'This evening' }).click();
  // Tapping the chip edits or cancels it.
  await row(page, 'lena').getByRole('button', { name: /^Reminder Today 18:00/ }).click();
  await page.getByRole('dialog', { name: 'Remind me about Lena' }).getByRole('button', { name: 'Cancel reminder' }).click();
  await expect(row(page, 'lena').locator('.row-reminder')).toHaveCount(0);
  await drag(page, row(page, 'lena'), 230);
  await settled(page);
  await row(page, 'lena').getByRole('button', { name: 'Set a reminder' }).click();
  await page.getByRole('dialog', { name: 'Remind me about Lena' }).getByRole('button', { name: 'In 1 hour' }).click();
  await page.clock.fastForward('01:01:00');
  await expect(page.getByRole('status').filter({ hasText: 'Reminder: Lena' })).toBeVisible();
});

test('desktop: the hover ⋯ and a right-click open the same six actions as a menu', async ({ page }) => {
  test.skip(page.viewportSize()!.width < 900, 'Hover and right-click are desktop interactions.');
  await openChats(page);
  await row(page, 'lena').hover();
  const more = row(page, 'lena').getByRole('button', { name: 'More actions for Lena' });
  await expect(more).toBeVisible();
  await more.click();
  const menu = page.getByRole('menu', { name: 'Actions for Lena' });
  await expect(menu.getByRole('menuitem')).toHaveText(['Mark as unread', 'Pin', 'Remind…', 'Archive', 'Delete', 'Mute…']);
  await expect(menu.getByRole('menuitem').first()).toBeFocused();
  await page.keyboard.press('ArrowDown');
  await expect(menu.getByRole('menuitem', { name: 'Pin' })).toBeFocused();
  await page.keyboard.press('Escape');
  await expect(menu).toHaveCount(0);
  await expect(more).toBeFocused();
  // Right-click: the same menu at the pointer.
  await item(page, 'lena').click({ button: 'right' });
  await expect(menu).toBeVisible();
  await menu.getByRole('menuitem', { name: 'Pin' }).click();
  await expect(page.locator('.chat-swipe-row').first()).toHaveAttribute('data-chat-id', 'lena');
});
