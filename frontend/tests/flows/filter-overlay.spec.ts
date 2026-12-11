import { congressEvents } from '../../src/lib/conference-schedule';
import { test, expect } from '@playwright/test';
import { events, spaces, conversations } from '../../src/lib/fixtures';
import { healthy } from '../helpers';

test('section overlays retain working event, community and chat filters', async ({ page }) => {
  await page.goto('/#events');
  const nav = page.getByRole('navigation', { name: 'Main navigation' });
  for (const section of ['events', 'spaces', 'chats'] as const) {
    if (section !== 'events') await nav.getByRole('link', { name: section === 'spaces' ? 'Communities' : 'Chats', exact: true }).click();
    const selector = section === 'chats' ? '#main-content .chat-items .chat-item' : '#main-content .gathering';
    const all = section === 'events' ? events.length + congressEvents.filter(event => !event.parentEventId).length : section === 'spaces' ? spaces.length : conversations.length;
    const filtered = section === 'events' ? events.filter(item => item.going).length : section === 'spaces' ? spaces.filter(item => item.saved).length : conversations.filter(item => item.unread > 0).length;
    await expect(page.locator(selector)).toHaveCount(all);
    const trigger = page.getByRole('button', { name: 'Search and filter', exact: true });
    await trigger.click();
    const panel = page.getByRole('dialog', { name: `Filter ${section === 'spaces' ? 'communities' : section}`, exact: true });
    await expect(panel).toBeVisible();
    await expect(page.locator('.global-search')).toHaveCount(0);
    await panel.getByRole('button', { name: section === 'events' ? 'Going' : section === 'spaces' ? 'Saved' : 'Unread only', exact: true }).click();
    await expect(page.locator(selector)).toHaveCount(filtered);
    await panel.getByRole('button', { name: 'Show results', exact: true }).click();
    await expect(panel).not.toBeVisible();
    await expect(trigger).toHaveAttribute('data-active', 'true');
    await trigger.click();
    await panel.getByRole('button', { name: 'Reset filters', exact: true }).click();
    await expect(page.locator(selector)).toHaveCount(all);
    await page.keyboard.press('Escape');
    await expect(panel).not.toBeVisible();
    await healthy(page);
  }
});
