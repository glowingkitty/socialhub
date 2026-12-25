import { test, expect, type Locator, type Page, type Request } from '@playwright/test';
import { conversations, people } from '../../src/lib/fixtures';

// Marco, 28 Nov: Chats is one list of all chats; the existing filter adds All, Close friends,
// People you've met (and Groups, Unread); an active filter shows a count badge and a
// "Filtered: … · Clear" hint; close-friend status is evaluated on the device only.

const rows = (page: Page) => page.locator('.conversation-list [data-chat-id], .conversation-list .chat-swipe-row');
const chatButtons = (page: Page) => page.locator('.conversation-list').getByRole('button', { name: /^Open conversation with / });
const names = (page: Page) => chatButtons(page).evaluateAll((nodes) =>
  nodes.map((node) => node.getAttribute('aria-label')!.replace(/^Open conversation with /, '').split(',')[0]));
const person = (id: string) => people.find((item) => item.id === id);
const visible = conversations.filter((chat) => !chat.archived);

/** Pills in the refined sheet (radio buttons and checkboxes), tabs and toggles in the earlier one. */
const who = (panel: Locator, name: string) => panel.getByRole('tab', { name, exact: true }).or(panel.locator('.choice-pill').filter({ has: panel.page().getByRole('radio', { name, exact: true }) }));
const unread = (panel: Locator) => panel.getByRole('button', { name: 'Unread only', exact: true }).or(panel.locator('.choice-pill').filter({ hasText: 'Unread' }));
async function choose(page: Page, label: string) {
  await page.getByRole('button', { name: 'Search and filter', exact: true }).click();
  const panel = page.getByRole('dialog', { name: 'Filter chats', exact: true });
  await who(panel, label).click();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
}

test('no profile sections: all chats in one list by default', async ({ page }) => {
  await page.goto('/#chats');
  await expect(chatButtons(page)).toHaveCount(visible.length);
  await expect(page.getByRole('tablist', { name: 'Conversation profile' })).toHaveCount(0);
  await expect(page.getByText('Sub Community X')).toHaveCount(0);
  await expect(page.getByText(/private profile|Public profile/)).toHaveCount(0);
  await expect(page.locator('.filtered-hint')).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Search and filter', exact: true })).not.toHaveAttribute('data-active', 'true');
});

test('each filter shows the right chats, with a count badge and a clear hint', async ({ page }) => {
  const requests: Request[] = [];
  page.on('request', (request) => requests.push(request));
  await page.goto('/#chats');
  const trigger = page.getByRole('button', { name: 'Search and filter', exact: true });
  const expected = (test: (ids: string[]) => boolean) => visible.filter((chat) => test(chat.personIds)).map((chat) => chat.title).sort();

  await choose(page, 'Close friends');
  const close = expected((ids) => ids.every((id) => person(id)?.connected && person(id)?.closeFriend));
  expect((await names(page)).sort()).toEqual(close);
  await expect(trigger).toHaveAttribute('data-active', 'true');
  await expect(trigger.locator('.filter-count')).toHaveText('1');
  await expect(page.locator('.filtered-hint')).toContainText('Filtered: Close friends');

  await choose(page, 'People you’ve met');
  expect((await names(page)).sort()).toEqual(expected((ids) => ids.every((id) => person(id)?.connected)));
  await choose(page, 'Groups');
  expect((await names(page)).sort()).toEqual(expected((ids) => ids.length > 1));

  // Two filters: the badge counts both.
  await trigger.click();
  const panel = page.getByRole('dialog', { name: 'Filter chats', exact: true });
  await who(panel, 'People you’ve met').click();
  await unread(panel).click();
  await panel.getByRole('button', { name: 'Show results', exact: true }).click();
  await expect(trigger.locator('.filter-count')).toHaveText('2');
  await expect(page.locator('.filtered-hint')).toContainText('Filtered: People you’ve met · Unread');

  // Clear returns to All.
  await page.locator('.filtered-hint').getByRole('button', { name: 'Clear', exact: true }).click();
  expect((await names(page)).length).toBe(visible.length);
  await expect(trigger).not.toHaveAttribute('data-active', 'true');
  await expect(page.locator('.filtered-hint')).toHaveCount(0);

  // Remembered while the app is open, reset to All on launch.
  await choose(page, 'Close friends');
  await page.goto('/#people');
  await page.getByRole('navigation', { name: 'Main navigation' }).getByRole('link', { name: 'Chats', exact: true }).click();
  await expect(page.locator('.filtered-hint')).toContainText('Close friends');
  await page.reload();
  await expect(page.locator('.filtered-hint')).toHaveCount(0);

  // Close-friend status never leaves the device.
  for (const request of requests) expect(`${request.url()} ${request.postData() ?? ''}`).not.toMatch(/close.?friend|"close"/i);
  void rows;
});
