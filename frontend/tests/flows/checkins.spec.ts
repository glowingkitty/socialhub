import { expect, test, type Page } from '@playwright/test';

// docs/specs/check-ins.md: "I'm here" at an event you're interested in and at a saved space.
test.use({ timezoneId: 'Europe/Berlin', geolocation: { latitude: 52.4839, longitude: 13.4318 } });

/** The sample "Neurodivergent Crafting Night" runs Fri, Oct 23, 18:00–21:00. */
const DURING = new Date('2026-10-23T18:30:00+02:00');

/** The sheet's button: "I'm here", in the refined design "Check in". */
const checkIn = /^(I'm here|Check in)$/;

async function people(page: Page) {
  // The interest is saved; open People fresh (on a phone the event pane would cover it).
  await page.goto('/#people');
  await expect(page.locator('[data-component="PeopleCheckins"]')).toBeAttached();
}

test('event check-in: banner, sheet, who is here (met first), I left', async ({ page }) => {
  await page.clock.setFixedTime(DURING);
  await page.goto('/?panel=event:crafting#events');
  const pane = page.getByRole('region', { name: 'Event details', exact: true });
  await pane.getByRole('button', { name: 'Interested', exact: true }).click();
  await people(page);

  const banner = page.locator('[data-component="CheckinBanner"]');
  await expect(banner).toContainText('Your event is on now – did you arrive?');
  await expect(banner).toContainText('Neurodivergent Crafting Night');
  await banner.getByRole('button', { name: 'Check in' }).click();

  const sheet = page.getByRole('dialog').filter({ hasText: 'Neurodivergent Crafting Night' });
  await expect(sheet).toContainText("People at this event can see you're here; people you've met see it first.");
  // No audience question for events: the event decides who sees it.
  await expect(sheet.getByRole('radio')).toHaveCount(0);
  await sheet.getByRole('button', { name: checkIn }).click();
  await expect(sheet).toBeHidden();

  const here = page.locator('[data-component="HereNow"][data-kind="event"]');
  await expect(here.getByRole('heading')).toHaveText('At Neurodivergent Crafting Night now');
  await expect(here).toContainText(/You're checked in until (21:00|9:00\sPM)/);
  await expect(banner).toBeHidden();
  // People you've met first, never a place: only "at the event".
  const ids = await here.locator('[data-here-id]').evaluateAll((nodes) => nodes.map((n) => [n.getAttribute('data-here-id'), n.hasAttribute('data-met')]));
  expect(ids.slice(0, 2).every(([, met]) => met)).toBe(true);
  expect(ids.slice(2).every(([, met]) => !met)).toBe(true);
  await expect(here.locator('.here-now-caption').first()).toHaveText('at the event');
  await expect(here).toContainText('more person without a public profile is here');

  await here.getByRole('button', { name: 'I left' }).click();
  await expect(here).toBeHidden();
  await expect(banner).toBeVisible();
  // Not now hides it for today.
  await banner.getByRole('button', { name: 'Not now' }).click();
  await expect(banner).toBeHidden();
});

test('space check-in: near a saved space, ask once with Nobody preselected, saved-space filter', async ({ page, context }) => {
  await context.grantPermissions(['geolocation']);
  await page.clock.setFixedTime(DURING);
  await page.addInitScript(() => localStorage.setItem('socialhub-demo-checkins', JSON.stringify({ settings: { nearby: true } })));
  await page.goto('/#people');

  const banner = page.locator('[data-component="CheckinBanner"][data-kind="space"]');
  await expect(banner).toContainText("You're near The Open Studio – did you arrive?");
  // A connection checked in at a space this account saved shows; one at an unsaved space never does.
  const studio = page.locator('[data-component="HereNow"][data-kind="space"]', { hasText: 'At The Open Studio now' });
  await expect(studio.locator('[data-here-id="lena"]')).toBeVisible();
  await expect(page.getByText('At Neighbourhood Garden now')).toHaveCount(0);

  await banner.getByRole('button', { name: 'Check in' }).click();
  const sheet = page.getByRole('dialog').filter({ hasText: 'The Open Studio' });
  await expect(sheet.getByRole('radio', { name: /Nobody/ })).toBeChecked();
  const notify = sheet.getByRole('switch', { name: /Also send a notification/ });
  await expect(notify).toBeDisabled();
  await sheet.getByRole('radio', { name: /People I've met/ }).check();
  await expect(notify).not.toBeChecked();
  await notify.check();
  await sheet.getByRole('button', { name: checkIn }).click();
  await expect(sheet).toBeHidden();
  await expect(studio).toContainText(/You're checked in until (21:30|9:30\sPM)/);
  await expect(banner).toBeHidden();

  // The answer is the default now: the next check-in doesn't ask again.
  await studio.getByRole('button', { name: 'I left' }).click();
  await banner.getByRole('button', { name: 'Check in' }).click();
  await expect(page.getByRole('dialog').filter({ hasText: 'The Open Studio' }).getByRole('radio')).toHaveCount(0);
  const stored = await page.evaluate(() => JSON.parse((globalThis as any).__shStored('socialhub-demo-checkins') ?? '{}'));
  expect(stored.settings).toMatchObject({ audience: 'met', notify: true, asked: true });
  // Nothing stored or sent carries a position.
  expect(JSON.stringify(stored)).not.toMatch(/latitude|longitude/);
});
