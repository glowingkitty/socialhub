import { test, expect } from '@playwright/test';

// Marco, 6 Dec 2026 (docs/specs/group-chats.md "The plus chooser"): "New group" on top, then only
// people you're connected with, the not-yet-chatted first and regular chats last
// (src/lib/chat-candidates.ts; the unit spec covers live accounts and dates).
test('the plus chooser: New group first, connected people only, regular chats last', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: 'Start a new chat' }).click();
  const chooser = page.getByRole('dialog', { name: 'Say hello to someone' });
  const buttons = chooser.getByRole('button');
  await expect(buttons.nth(1)).toContainText('New group');
  const options = chooser.locator('.people-options > button');
  const names = (await options.locator('strong').allTextContents()).map((name) => name.trim());
  // Not connected in the demo: never offered.
  expect(names).not.toContain('Sofia');
  expect(names).not.toContain('Amina');
  expect(names).toContain('Marco');
  // Christopher and Lena have chats from this week: last.
  expect(names.slice(-2)).toEqual(['Christopher', 'Lena']);

  await chooser.getByLabel('Search your people').fill('LEN');
  await expect(options).toHaveCount(1);
  await expect(options.first()).toContainText('@lena');
});
