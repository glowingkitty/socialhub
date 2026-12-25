import { expect, test } from '@playwright/test';
import { healthy, preview } from '../helpers';
import { settled } from '../settle';

// No infinite scroll (owner rule): 10 posts, an "Around you" break with nearby people, events
// and spaces, then "Show more posts"; the next 10 render only after a tap.

test('the feed shows 10 posts, the Around you break and Show more posts', async ({ page }) => {
  await preview(page, 'PostsOverview', 'paged');
  const entries = page.locator('.post-entry');
  await expect(entries).toHaveCount(10);
  // Grouping headings stay (the break may fall inside a group).
  await expect(page.locator('.group-heading').getByRole('heading')).toHaveText([/Berlin$/, /Potsdam$/]);
  const around = page.getByRole('region', { name: 'Around you' });
  await expect(around).toHaveCount(1);
  for (const heading of ['People nearby', 'Events nearby', 'Spaces nearby']) {
    await expect(around.getByRole('heading', { name: heading, exact: true })).toBeVisible();
  }
  await expect(around.getByRole('link', { name: 'See people' })).toHaveAttribute('href', /#people$/);
  await expect(around.getByRole('link', { name: 'See events' })).toHaveAttribute('href', /#events$/);
  await expect(around.getByRole('link', { name: 'See spaces' })).toHaveAttribute('href', /#communities$/);
  // Order: the 10th post, the break, the button.
  const order = await page.evaluate(() => {
    const tenth = document.querySelectorAll('.post-entry')[9];
    const section = document.querySelector('[data-around-you]')!;
    const button = document.querySelector('.posts-more-button')!;
    return [tenth.compareDocumentPosition(section) & Node.DOCUMENT_POSITION_FOLLOWING, section.compareDocumentPosition(button) & Node.DOCUMENT_POSITION_FOLLOWING];
  });
  expect(order).toEqual([4, 4]); // DOCUMENT_POSITION_FOLLOWING

  const more = page.getByRole('button', { name: 'Show more posts' });
  await more.click();
  await settled(page);
  await expect(entries).toHaveCount(20);
  await expect(page.locator('[data-around-you]')).toHaveCount(2);
  // Focus moves to the first new post.
  await expect(entries.nth(10)).toBeFocused();
  await more.click();
  await expect(entries).toHaveCount(25);
  // All 25 shown: no third break and no button.
  await expect(page.locator('[data-around-you]')).toHaveCount(2);
  await expect(more).toHaveCount(0);
  await healthy(page);
});

test('the grid shows 10 tiles, the break and Show more posts', async ({ page }) => {
  await preview(page, 'PostsOverview', 'pagedGrid');
  const tiles = page.locator('.post-grid-tile');
  await expect(tiles).toHaveCount(10);
  await expect(page.locator('[data-around-you]')).toHaveCount(1);
  const last = await tiles.last().boundingBox();
  const section = await page.locator('[data-around-you]').boundingBox();
  expect(section!.y).toBeGreaterThan(last!.y + last!.height);
  await page.getByRole('button', { name: 'Show more posts' }).click();
  await expect(tiles).toHaveCount(20);
  await expect(tiles.nth(10)).toBeFocused();
  await healthy(page);
});

test('Around you hides a sub-row without items', async ({ page }) => {
  await preview(page, 'AroundYou', 'peopleOnly');
  const around = page.getByRole('region', { name: 'Around you' });
  await expect(around.getByRole('heading', { name: 'People nearby' })).toBeVisible();
  await expect(around.getByRole('heading', { name: 'Events nearby' })).toHaveCount(0);
  await expect(around.getByRole('heading', { name: 'Spaces nearby' })).toHaveCount(0);
  await healthy(page);
});
