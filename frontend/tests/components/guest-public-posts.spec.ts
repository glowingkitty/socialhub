import { expect, test } from '@playwright/test';

// Public posts seen without an account show each author's own username (never another name).
test('guest public posts show their own authors', async ({ page }) => {
  await page.goto('/dev/preview/pages/PostsPage?chrome=0&variant=guest');
  const list = page.locator('[data-group="city:berlin"]');
  await expect(list.locator('.post-card')).toHaveCount(2);
  await expect(list.locator('.post-card .author strong')).toHaveText(['harbourlight', 'paperfox']);
});

test('the author row has no background or shadow, also when it cannot be tapped', async ({ page }) => {
  await page.goto('/dev/preview/pages/PostsPage?chrome=0&variant=guest');
  const author = page.locator('[data-group="city:berlin"]').locator('.post-card .author').first();
  const style = await author.evaluate((element) => { const s = getComputedStyle(element); return { bg: s.backgroundColor, filter: s.filter, shadow: s.boxShadow }; });
  expect(style).toEqual({ bg: 'rgba(0, 0, 0, 0)', filter: 'none', shadow: 'none' });
});

test('a guest public post keeps its location and platform links, and opens its map pin', async ({ page }) => {
  await page.goto('/dev/preview/pages/PostsPage?chrome=0&variant=guest');
  await expect(page.locator('[data-group="city:berlin"]').getByRole('heading', { name: /(^| )Berlin$/ })).toBeVisible();
  const post = page.locator('[data-post-id="guest-1"]');
  await post.getByRole('button', { name: 'Post details', exact: true }).click();
  const details = page.getByRole('dialog', { name: 'Post details', exact: true });
  // Its button opens the post where it was published, in a new tab.
  await page.evaluate(() => { window.open = (url) => { document.documentElement.dataset.opened = String(url); return null; }; });
  await details.getByRole('button', { name: 'Open post on Mastodon' }).click();
  await expect(page.locator('html')).toHaveAttribute('data-opened', 'https://example.com/post/1');
  await details.getByRole('button', { name: 'Close', exact: true }).click();
  await post.getByRole('button', { name: 'Show Berlin on the map' }).focus();
  await page.keyboard.press('Enter');
  const map = page.getByRole('region', { name: 'Map of posts' });
  await expect(map.locator('.focused-post-marker')).toBeInViewport();
  await map.locator('.focused-post-marker').click();
  await expect(page.getByRole('dialog', { name: /Post/i }).getByText('Evening light over the stalls.')).toBeVisible();
});

test('the public list switches to its chosen media grid', async ({ page }) => {
  await page.route('**/public/posts/guest-1/media/**', route => route.fulfill({
    contentType: 'image/png',
    body: Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGNgAAIAAAUAAen63NgAAAAASUVORK5CYII=', 'base64'),
  }));
  await page.goto('/dev/preview/pages/PostsPage?chrome=0&variant=guest');
  await expect(page.locator('[data-group="city:berlin"]').getByRole('heading', { name: /(^| )Berlin$/ })).toBeVisible();
  await page.evaluate(async () => {
    const modulePath = '/src/lib/floating.ts';
    const { floating } = await import(modulePath);
    floating.postsGrid = true;
  });
  const berlin = page.locator('[data-group="city:berlin"]');
  await expect(berlin.locator('.post-grid-tile[data-post-id="guest-1"]')).toBeVisible();
  await expect(berlin.locator('.post-card')).toHaveCount(0);
  await expect(berlin.locator('[data-post-id="guest-2"]')).toHaveCount(0);
});
