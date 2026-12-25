import { expect, test } from '@playwright/test';
import { readFile } from 'node:fs/promises';
import { openSettings } from '../settings';

// After Join or Interested the web asks "Add to your calendar?" (nothing downloads on its own);
// the star and Join change at once; the card's bottom line never runs under the buttons.
test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => { if (!localStorage.getItem('socialhub-calendar-prompt')) localStorage.setItem('socialhub-calendar-prompt', 'on'); });
});

test('starring asks first: calendar file, Google Calendar link or not now', async ({ page }) => {
  let downloads = 0;
  page.on('download', () => { downloads++; });
  await page.goto('/?panel=event:crafting#events');
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  const star = pane.getByRole('button', { name: 'Interested', exact: true });
  await star.click();
  await expect(star).toHaveAttribute('aria-pressed', 'true');
  const ask = page.getByRole('dialog', { name: 'Add to your calendar?' });
  await expect(ask).toBeVisible();
  expect(downloads).toBe(0);
  const google = ask.getByRole('link', { name: 'Open in Google Calendar' });
  const href = (await google.getAttribute('href'))!;
  expect(href).toContain('https://calendar.google.com/calendar/render?action=TEMPLATE');
  expect(new URL(href).searchParams.get('text')).toBe('Neurodivergent Crafting Night');
  await ask.getByRole('button', { name: 'Not now' }).click();
  await expect(ask).toBeHidden();
  expect(downloads).toBe(0);

  await pane.getByRole('button', { name: /^Join event/ }).click();
  await expect(ask).toBeVisible();
  const saved = page.waitForEvent('download');
  await ask.getByRole('button', { name: 'Download calendar file (.ics)' }).click();
  const ics = await readFile((await (await saved).path())!, 'utf8');
  expect(ics).toContain('SUMMARY:Neurodivergent Crafting Night');
  expect(ics).toContain('TRANSP:OPAQUE');
});

test('the setting turns the question off', async ({ page }) => {
  await page.goto('/');
  await openSettings(page, 'Notifications and reminders');
  await page.getByRole('switch', { name: /^Add joined events to (my )?calendar$/ }).uncheck();
  await page.goto('/?panel=event:crafting#events');
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await pane.getByRole('button', { name: 'Interested', exact: true }).click();
  await expect(pane.getByRole('button', { name: 'Interested', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await expect(page.getByRole('dialog', { name: 'Add to your calendar?' })).toHaveCount(0);
});

test('a card name never runs under the star and Join buttons', async ({ page }) => {
  for (const viewport of [{ width: 390, height: 844 }, { width: 320, height: 640 }, { width: 1440, height: 900 }]) {
    await page.setViewportSize(viewport);
    await page.goto('/#events');
    const cards = page.locator('.gathering-slot:has(.join-actions)');
    await expect(cards.first()).toBeVisible();
    const count = Math.min(await cards.count(), 12);
    for (let i = 0; i < count; i++) {
      const card = cards.nth(i);
      const actions = await card.locator('.join-actions').boundingBox();
      for (const line of await card.locator('.familiar > *, .item-card-people > *').all()) {
        const box = await line.boundingBox();
        if (!box || !actions) continue;
        const overlap = box.x < actions.x + actions.width && box.x + box.width > actions.x
          && box.y < actions.y + actions.height && box.y + box.height > actions.y;
        expect(overlap, `card ${i} at ${viewport.width}px`).toBe(false);
      }
    }
  }
});
