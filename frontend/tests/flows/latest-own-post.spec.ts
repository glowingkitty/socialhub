import { expect, test, type Page } from '@playwright/test';
import { ownPostTime } from '../latest-own-post';
import { viewControl } from '../post-views';
import { inNewLook } from '../refined';

/**
 * "Your latest post" on the Posts screen (owner decision, 5 Dec 2026): no stray comment link, the
 * heading styled like the city heading, a compact row in the list that opens the post right here,
 * and one row of own media in the grid that never mixes into the others' posts.
 */
const main = (page: Page) => page.locator('#main-content');

async function headingStyle(page: Page) {
  const titles = main(page).locator('.group-heading').getByRole('heading');
  await expect(titles.first()).toHaveText(/Your latest post$/);
  const [own, city] = await titles.evaluateAll((nodes) => nodes.slice(0, 2).map((node) => {
    const style = getComputedStyle(node);
    return `${style.fontSize}/${style.fontWeight}/${style.lineHeight}/${style.color}`;
  }));
  expect(own).toBe(city);
}

test('list: no stray comment link, a compact row that opens the post and returns to the same scroll', async ({ page }) => {
  await page.goto('/#posts');
  await expect(main(page).getByRole('form', { name: 'Create a post' })).toBeVisible();
  await expect(page.getByText('Lena commented on your post')).toHaveCount(0);
  await expect(page.locator('.post-comment-notice')).toHaveCount(0);
  await expect(main(page).getByText('Show my older posts')).toHaveCount(0);
  await headingStyle(page);

  const row = main(page).locator('.latest-own-row');
  await expect(row).toHaveCount(1);
  await expect(main(page).locator('[data-latest-own] article.post-card')).toHaveCount(0);
  const rowBox = (await row.boundingBox())!;
  const feedAvatar = (await main(page).locator('article.post-card .author .avatar').first().boundingBox())!;
  // The refined row has no picture of its own; it is as low as with one.
  if (!(await inNewLook(page))) expect((await row.locator('.latest-own-avatar').boundingBox())!.width).toBe(feedAvatar.width);
  expect(rowBox.height).toBeLessThanOrEqual(feedAvatar.height + 16);
  const text = row.locator('.latest-own-text');
  const lineHeight = await text.evaluate((node) => parseFloat(getComputedStyle(node).lineHeight));
  expect((await text.boundingBox())!.height).toBeLessThanOrEqual(lineHeight * 2 + 1);
  await expect(ownPostTime(page)).toBeVisible();
  // The fixture's latest post is text only: no thumbnail.
  await expect(row.locator('[data-latest-thumb]')).toHaveCount(0);
  // Others' posts start right below the row.
  expect((await main(page).locator('article.post-card').first().boundingBox())!.y).toBeLessThan(page.viewportSize()!.height);

  await page.mouse.wheel(0, 120);
  await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(0);
  const before = await page.evaluate(() => Math.round(scrollY));
  await row.click();
  const sheet = page.getByRole('dialog', { name: 'Your latest post' });
  await expect(sheet.locator('article.post-card')).toBeVisible();
  await expect(sheet.locator('[data-post-action="comments"]')).toHaveAttribute('aria-expanded', 'true');
  // Escape in a dialog opened from the sheet closes only that dialog.
  await sheet.locator('[data-post-action="audience"]').click();
  const audience = page.getByRole('dialog', { name: 'Post details' });
  await expect(audience).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(audience).toHaveCount(0);
  await expect(sheet).toBeVisible();
  await sheet.getByRole('button', { name: 'Close post' }).click();
  await expect(sheet).toHaveCount(0);
  await expect.poll(() => page.evaluate(() => Math.round(scrollY))).toBe(before);
});

test('grid: one row of own media posts, as many as the grid has columns, never in the others\' grid', async ({ page }) => {
  await page.goto('/#posts');
  await viewControl(page, 'grid').click();
  const own = main(page).locator('[data-latest-own="grid"]');
  await expect(own.locator('.post-grid-tile').first()).toBeVisible();
  await headingStyle(page);
  const columns = await main(page).locator('.section-list .post-grid').first()
    .evaluate((grid) => getComputedStyle(grid).gridTemplateColumns.split(' ').length);
  expect(columns).toBe(page.viewportSize()!.width < 600 ? 2 : 3);
  const visible = own.locator('.post-grid-tile:visible');
  await expect(visible).toHaveCount(columns);
  const tops = await visible.evaluateAll((tiles) => tiles.map((tile) => Math.round(tile.getBoundingClientRect().top)));
  expect(new Set(tops).size).toBe(1);
  await expect(own.locator('.post-grid-text')).toHaveCount(0);
  await expect(own.locator('.post-grid-latest')).toHaveCount(0);
  await expect(main(page).locator('.section-list [data-author-id="me"]')).toHaveCount(0);

  await visible.first().click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  await expect(viewer).toBeVisible();
  await expect(viewer.getByRole('button', { name: 'Like post' })).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(viewer).toHaveCount(0);
});

test('a media post: thumbnail in the row, opened in the full-screen viewer', async ({ page }) => {
  await page.goto('/dev/preview/PostsOverview?chrome=0&variant=latestPhoto');
  const row = page.locator('.latest-own-row');
  await expect(row.locator('[data-latest-thumb] img')).toBeVisible();
  const thumb = (await row.locator('[data-latest-thumb]').boundingBox())!;
  expect(Math.round(thumb.width)).toBe(Math.round(thumb.height));
  // The refined row names the time above it; the place is in the open post.
  const place = await inNewLook(page) ? page.locator('.viewer-meta') : row.locator('.latest-own-meta');
  if (!(await inNewLook(page))) await expect(place).toContainText('xHain');
  await row.click();
  const viewer = page.getByRole('dialog', { name: 'Fullscreen post media' });
  await expect(viewer).toBeVisible();
  if (await inNewLook(page)) await expect(place).toContainText('xHain');
  await expect(viewer.getByRole('button', { name: 'Like post' })).toBeVisible();
});

test('guests and people without posts see no "Your latest post"', async ({ page }) => {
  await page.goto('/dev/preview/PostsOverview?chrome=0&variant=list');
  await expect(page.locator('.section-list')).toBeVisible();
  await expect(page.locator('[data-latest-own]')).toHaveCount(0);
  await page.goto('/dev/preview/PostsOverview?chrome=0');
  await expect(page.locator('.post-grid-tile').first()).toBeVisible();
  await expect(page.locator('[data-latest-own]')).toHaveCount(0);
});

test('the latest own post advances to the first post in the ordered feed', async ({ page }) => {
  await page.goto('/#posts');
  const first = await page.locator('#main-content .section-list .post-entry').first().getAttribute('data-post-id');
  await page.locator('.latest-own-open').click();
  await page.getByRole('dialog', { name: 'Your latest post' }).getByRole('button', { name: 'Next media' }).press('Enter');
  await expect(page.locator('dialog.media-viewer .viewer-item')).toHaveAttribute('data-post-id', first ?? '');
});
