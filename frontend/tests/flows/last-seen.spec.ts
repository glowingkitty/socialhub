import { expect, test } from '@playwright/test';
import { closeSettings, openSettings } from '../settings';

// Rough last seen (docs/specs/last-seen.md): under the name in a one-to-one chat and on the
// profile of someone met in person, never an exact time, never in groups; the Privacy switch
// is mutual and takes effect at once.
test('last seen shows for people met in person, never in groups, and the switch hides it at once', async ({ page }) => {
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole('log', { name: 'Messages' }).waitFor();
  const header = page.locator('.chat-header').last();
  await expect(header.getByTestId('chat-last-seen')).toHaveText('Active today');
  await expect(header.getByTestId('chat-last-seen')).toBeVisible(); // on wide screens too
  await expect(header.locator('.partner')).toHaveAccessibleName('Christopher');
  await expect(header.locator('.partner')).toHaveAccessibleDescription('Active today');

  // The profile says the same, under the name.
  await header.locator('.partner img').click();
  await expect(page.getByTestId('profile-last-seen').last()).toHaveText('Active today');

  // Groups never show it.
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Friday Makers, group/ }).first().click();
  await page.getByRole('log', { name: 'Messages' }).waitFor();
  await expect(page.locator('.chat-header').last().getByTestId('chat-last-seen')).toHaveCount(0);

  // Off in Privacy: nobody's shows any more (mutual).
  const menu = await openSettings(page, 'Privacy and security');
  const toggle = menu.getByTestId('last-seen-setting');
  await expect(toggle).toBeChecked();
  await expect(menu.getByText(/Show when I was last active|Last active/).first()).toBeVisible();
  await toggle.uncheck();
  await expect(menu.getByRole('status').filter({ hasText: 'Saved.' })).toBeVisible();
  await closeSettings(page);
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole('log', { name: 'Messages' }).waitFor();
  await expect(page.locator('.chat-header').last().getByTestId('chat-last-seen')).toHaveCount(0);

  // On again: back at once, and it survives a reload.
  await page.goto('/#chats');
  await page.reload();
  await expect(page.getByRole('button', { name: /^Open conversation with Christopher/ }).first()).toBeVisible({ timeout: 15_000 });
  const again = await openSettings(page, 'Privacy and security');
  await expect(again.getByTestId('last-seen-setting')).not.toBeChecked();
  await again.getByTestId('last-seen-setting').check();
  await closeSettings(page);
  await page.goto('/#chats');
  await page.getByRole('button', { name: /^Open conversation with Christopher/ }).first().click();
  await expect(page.locator('.chat-header').last().getByTestId('chat-last-seen')).toHaveText('Active today');
});
