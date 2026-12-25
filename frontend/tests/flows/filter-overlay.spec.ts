import { test, expect } from '@playwright/test';
import { events, spaces, conversations } from '../../src/lib/fixtures';
import { GATHERING, resetButton, showButton } from '../filters';
import { healthy } from '../helpers';
import { inNewLook } from '../refined';

test('section overlays retain working event, space and chat filters', async ({ page }) => {
  await page.goto('/#events');
  const nav = page.getByRole('navigation', { name: 'Main navigation' });
  for (const section of ['events', 'spaces', 'chats'] as const) {
    if (section !== 'events') await nav.getByRole('link', { name: section === 'spaces' ? 'Spaces' : 'Chats', exact: true }).click();
    const selector = section === 'chats' ? '#main-content .chat-items .chat-item' : `#main-content ${GATHERING}`;
    const all = section === 'events' ? events.length + 1 : section === 'spaces' ? spaces.length : conversations.length;
    const filtered = section === 'events' ? events.filter(item => item.going).length : section === 'spaces' ? spaces.filter(item => item.saved).length : conversations.filter(item => item.unread > 0).length;
    await expect(page.locator(selector)).toHaveCount(all);
    const trigger = page.getByRole('button', { name: 'Search and filter', exact: true });
    await trigger.click();
    const panel = page.getByRole('dialog', { name: `Filter ${section}`, exact: true });
    await expect(panel).toBeVisible();
    await expect(page.locator('.global-search')).toHaveCount(0);
    if (await inNewLook(page)) await (section === 'chats' ? panel.getByRole('checkbox', { name: 'Unread', exact: true })
      : panel.getByRole('switch', { name: section === 'events' ? 'I’m going' : 'Saved', exact: true })).check({ force: true });
    else await panel.getByRole('button', { name: section === 'events' ? 'Going' : section === 'spaces' ? 'Saved' : 'Unread only', exact: true }).click();
    await expect(page.locator(selector)).toHaveCount(filtered);
    await showButton(panel).click();
    await expect(panel).not.toBeVisible();
    await expect(trigger).toHaveAttribute('data-active', 'true');
    await trigger.click();
    await resetButton(panel).click();
    await expect(page.locator(selector)).toHaveCount(all);
    await page.keyboard.press('Escape');
    await expect(panel).not.toBeVisible();
    await healthy(page);
  }
});
