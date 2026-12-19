import { expect, test } from '@playwright/test';

// Conferences (docs/specs/conference-schedules.md) in the browser demo: the programme on the parent
// page, the star rule, sessions only in search, the source footer and change notices.

const OPENING = '40c3-67fc59ed-a487-5e7c-97bf-1a508a460e10';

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
  await pane.getByRole('button', { name: /Opening Ceremony/ }).click();
  await expect(pane.getByRole('button', { name: 'Interested', exact: true })).toBeEnabled();
  await expect(pane.getByText('Mark 40C3 as Going or Interested first')).toHaveCount(0);
  await pane.getByRole('button', { name: /^Join event/ }).click();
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
  await page.getByRole('button', { name: 'Search and filter', exact: true }).click();
  await page.getByRole('textbox', { name: 'Search events' }).fill('Opening Ceremony');
  const session = page.getByRole('button', { name: /^View 40C3: Opening Ceremony/ });
  await expect(session).toBeVisible();
  await expect(session.getByText('At 40C3 · ticket required')).toBeVisible();
  await page.getByRole('dialog', { name: 'Filter events' }).getByRole('button', { name: 'Close filters' }).click();
  await session.click();
  await expect(page.getByRole('heading', { name: '40C3: Opening Ceremony' })).toBeVisible();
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
  await pane.getByRole('button', { name: /Opening Ceremony/ }).click();
  await pane.getByRole('button', { name: /^Join event/ }).click();
  await expect(pane.getByRole('region', { name: 'Schedule changes' })).toContainText('Back on the schedule');
  await pane.getByRole('button', { name: 'Got it' }).click();
  await expect(pane.getByRole('region', { name: 'Schedule changes' })).toHaveCount(0);
});
