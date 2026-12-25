import { expect, test } from '@playwright/test';
import { settled } from '../settle';

test('the Posts feed pages 10 at a time and the break links into People', async ({ page }) => {
  await page.goto('/#posts');
  const main = page.locator('#main-content');
  const entries = main.locator('.post-entry:not([data-pinned-post])');
  await expect(entries).toHaveCount(10);
  await expect(main.locator('[data-latest-own="list"]').getByRole('heading')).toHaveText(/Your latest post$/);
  await expect(main.locator('[data-latest-own="list"] [data-pinned-post]')).toHaveCount(1);
  const more = main.getByRole('button', { name: 'Show more posts' });
  await more.click();
  await expect(entries).toHaveCount(20);
  await settled(page);
  const around = main.getByRole('region', { name: 'Around you' }).first();
  await around.scrollIntoViewIfNeeded();
  await expect(around.getByRole('heading', { name: 'People nearby' })).toBeVisible();
  await around.getByRole('link', { name: 'See people' }).click();
  await expect(page).toHaveURL(/#people$/);
});

test('the Posts grid pages 10 tiles at a time', async ({ page }) => {
  await page.goto('/#posts');
  await page.getByRole('button', { name: 'Show grid' }).click();
  // The others' posts (the own media row above is not paged).
  const tiles = page.locator('#main-content .section-list .post-grid-tile');
  await expect(tiles).toHaveCount(10);
  await expect(page.locator('#main-content [data-around-you]')).toHaveCount(1);
  await page.locator('#main-content').getByRole('button', { name: 'Show more posts' }).click();
  await expect.poll(() => tiles.count()).toBeGreaterThan(10);
});
