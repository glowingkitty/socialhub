import { searchList } from '../gatherings';
import { inNewLook } from '../refined';
import { expect, test } from '@playwright/test';

// Conferences (docs/specs/conference-schedules.md) in the browser demo: the programme on the parent
// page, the star rule, sessions only in search, the source footer and change notices.

const OPENING = '40c3-67fc59ed-a487-5e7c-97bf-1a508a460e10';

// The demo's conference was from 27 to 30 December 2026: the tests stay before it, or nothing can be joined any more.
test.beforeEach(({ page }) => page.clock.setFixedTime(new Date('2026-12-20T12:00:00Z')));

test('sessions are starred only after the conference is marked, and the footer names the source', async ({ page }) => {
  await page.goto(`/?panel=event:${OPENING}#events`);
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await expect(pane.getByRole('heading', { name: '40C3: Opening Ceremony' })).toBeVisible();
  await expect(pane.getByText('Ticket required', { exact: true })).toBeVisible();
  await expect(pane.getByRole('button', { name: 'Interested', exact: true })).toBeDisabled();
  await expect(pane.getByText('Mark 40C3 as Going or Interested first to star sessions')).toBeVisible();
  await expect(pane.getByTestId('imported-footer')).toContainText('Imported automatically. Organising this?');
  await expect(pane.getByRole('link', { name: 'Open this event at the source' })).toHaveAttribute('href', /events\.ccc\.de/);
  // Mark the conference, then the session can be starred and shows in My upcoming events.
  await page.goto('/?panel=event:40c3#events');
  await pane.getByRole('button', { name: /^Join event/ }).click();
  await expect(pane.getByRole('button', { name: /Leave event/ })).toBeVisible();
  // One tap in the schedule saves a session; its page then knows it.
  await pane.getByRole('button', { name: 'Save 40C3: Opening Ceremony', exact: true }).click();
  await expect(pane.getByRole('button', { name: 'Going to 40C3: Opening Ceremony', exact: true })).toHaveAttribute('aria-pressed', 'true');
  await pane.getByRole('button', { name: /^40C3: Opening Ceremony/ }).click();
  await expect(pane.getByRole('button', { name: 'Interested', exact: true })).toBeEnabled();
  await expect(pane.getByText('Mark 40C3 as Going or Interested first')).toHaveCount(0);
  await expect(pane.getByRole('button', { name: /Leave event/ })).toBeVisible();
});

test('the parent page shows the programme by day and room with its source', async ({ page }) => {
  await page.goto('/?panel=event:40c3#events');
  const schedule = page.getByRole('region', { name: 'Schedule' });
  await expect(schedule.getByRole('heading', { level: 3 }).first()).toBeVisible();
  await expect(schedule.getByRole('link', { name: /^Schedule data: / })).toHaveAttribute('href', /^https:\/\//);
  await expect(schedule.getByRole('note')).toContainText('Mark 40C3 as Going or Interested first');
});

test('searching finds sessions marked with their conference and ticket', async ({ page }) => {
  await page.goto('/#events');
  await searchList(page, 'events', 'Opening Ceremony');
  const session = page.getByRole('button', { name: /^View 40C3: Opening Ceremony/ });
  await expect(session).toBeVisible();
  if (await inNewLook(page)) {
    const card = page.locator('.item-card').filter({ has: session });
    await expect(card.getByText(/· 40C3$/)).toBeVisible();
    await expect(card.getByText('Ticket required')).toBeVisible();
  } else await expect(session.getByText('At 40C3 · ticket required')).toBeVisible();
  await session.click();
  await expect(page.getByRole('region', { name: 'Event details', exact: true }).getByRole('heading', { name: '40C3: Opening Ceremony' })).toBeVisible();
});

test('a starred session that came back is announced on its page', async ({ page }) => {
  // This device last saw the session cancelled; the feed has it back now.
  await page.addInitScript((id) => {
    if (!localStorage.getItem('socialhub.conference-notices')) {
      localStorage.setItem('socialhub.conference-notices', JSON.stringify({ seen: { [id]: { revision: -1, cancelled: true } }, notified: {} }));
    }
  }, OPENING);
  await page.goto('/?panel=event:40c3#events');
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await pane.getByRole('button', { name: /^Join event/ }).click();
  await pane.getByRole('button', { name: /^40C3: Opening Ceremony/ }).click();
  await pane.getByRole('button', { name: /^Join event/ }).click();
  await expect(pane.getByRole('region', { name: 'Schedule changes' })).toContainText('Back on the schedule');
  await pane.getByRole('button', { name: 'Got it' }).click();
  await expect(pane.getByRole('region', { name: 'Schedule changes' })).toHaveCount(0);
});
