import { expect, test, type Locator, type Page } from '@playwright/test';
import { settled } from '../settle';

// Owner request (iPad, TestFlight 13): past events, local-first. A profile's Events tab and My
// events ("Show all" under My upcoming events) switch between Upcoming and Past; past is newest
// first and an event you went to says "Went". The demo's past events are its own history
// (fixtures.ts `pastEvents`, event-history.ts). Apple: EventsPastUITests.

const titles = (scope: Locator) => scope.locator('.gathering strong');
const timeSwitch = (scope: Locator | Page) => scope.getByRole('radiogroup', { name: 'Upcoming or past events' });

test('your profile switches between upcoming and past events; past ones you went to say Went', async ({ page }) => {
  await page.goto('/?panel=profile:me#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await profile.getByRole('tab', { name: 'Events' }).click();
  const time = timeSwitch(profile);
  await expect(time.getByRole('radio', { name: 'Upcoming' })).toHaveAttribute('aria-checked', 'true');
  await expect(titles(profile)).toHaveText(['Sunday Drawing Circle']);
  await time.getByRole('radio', { name: 'Past' }).click();
  await settled(page);
  await expect(time.getByRole('radio', { name: 'Past' })).toHaveAttribute('aria-checked', 'true');
  await expect(titles(profile)).toHaveText(['Repair Café: Lamps and Radios', 'Harvest Day in the Garden']);
  await expect(profile.locator('.gathering .status')).toHaveText(['Went', 'Went']);
  await expect(profile.locator('.gathering .status', { hasText: 'Going' })).toHaveCount(0);
  // Past events have no Join button any more.
  await expect(profile.locator('.gathering-slot .join-actions')).toHaveCount(0);
  await page.screenshot({ path: `test-results/events-past/profile-past-${test.info().project.name}.png` });
  // Keyboard: arrows move between the two.
  await time.getByRole('radio', { name: 'Past' }).focus();
  await page.keyboard.press('ArrowLeft');
  await expect(time.getByRole('radio', { name: 'Upcoming' })).toHaveAttribute('aria-checked', 'true');
  await expect(time.getByRole('radio', { name: 'Upcoming' })).toBeFocused();
});

test('another profile shows the past events they went to, newest first', async ({ page }) => {
  await page.goto('/?panel=profile:lena#people');
  const profile = page.getByRole('region', { name: 'Profile details' });
  await profile.getByRole('tab', { name: 'Events' }).click();
  await timeSwitch(profile).getByRole('radio', { name: 'Past' }).click();
  await expect(titles(profile)).toHaveText(['Sketching Walk Along the Canal', 'Harvest Day in the Garden']);
  // Only the one you went to has your chip.
  await expect(profile.locator('.gathering .status')).toHaveText(['Went']);
  await expect(profile.getByText('Lena went').first()).toBeVisible();
});

test('Show all opens My events with upcoming and past; a past event opens', async ({ page }) => {
  await page.goto('/#events');
  const showAll = page.getByTestId('events-show-all');
  await expect(showAll).toHaveText('Show all (1)');
  await showAll.click();
  const mine = page.getByTestId('my-events');
  await expect(mine.getByRole('heading', { name: 'My events' })).toBeVisible();
  await expect(titles(mine)).toHaveText(['Sunday Drawing Circle']);
  await timeSwitch(mine).getByRole('radio', { name: 'Past' }).click();
  await expect(titles(mine)).toHaveText(['Sketching Walk Along the Canal', 'Repair Café: Lamps and Radios', 'Harvest Day in the Garden']);
  await expect(mine.locator('.gathering .status')).toHaveText(['Went', 'Went']);
  await page.screenshot({ path: `test-results/events-past/my-events-past-${test.info().project.name}.png` });
  await mine.getByRole('button', { name: 'View Harvest Day in the Garden' }).click();
  await expect(page.getByRole('heading', { level: 1, name: 'Harvest Day in the Garden' })).toBeVisible();
});

test('My events goes back to the Events tab', async ({ page }) => {
  await page.goto('/#events');
  await page.getByTestId('events-show-all').click();
  await page.getByTestId('my-events').getByRole('button', { name: 'Back to Events' }).click();
  await expect(page.getByTestId('my-events')).toHaveCount(0);
  await expect(page.getByRole('heading', { name: 'My upcoming events' })).toBeVisible();
});

// Columns follow the width the list gets: one on a phone, two from 700px (iPad portrait and
// landscape, desktop windows).
for (const [width, height, columns] of [[390, 844, 1], [820, 1180, 2], [1180, 820, 2], [1440, 900, 2]] as const) {
  test(`My events lays out ${columns} card column(s) at ${width}px`, async ({ page }, info) => {
    test.skip(info.project.name !== 'laptop', 'The size is set explicitly.');
    await page.setViewportSize({ width, height });
    await page.goto('/#events');
    await page.getByTestId('events-show-all').click();
    const mine = page.getByTestId('my-events');
    await timeSwitch(mine).getByRole('radio', { name: 'Past' }).click();
    const list = mine.locator('.collection-card-list');
    await expect.poll(() => list.evaluate((element) => getComputedStyle(element).gridTemplateColumns.split(' ').length)).toBe(columns);
    const boxes = await mine.locator('.gathering').evaluateAll((items) => items.map((item) => item.getBoundingClientRect().toJSON()));
    if (columns === 2) {
      expect(boxes[1].y).toBeCloseTo(boxes[0].y, 0);
      expect(boxes[1].x - boxes[0].x - boxes[0].width).toBeCloseTo(12, 0);
    }
    for (const box of boxes) expect(box.width).toBeLessThanOrEqual(640);
    await page.screenshot({ path: `test-results/events-past/my-events-${width}.png` });
  });
}
