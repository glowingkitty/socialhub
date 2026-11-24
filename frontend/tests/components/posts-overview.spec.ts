import { expect, test } from '@playwright/test';

test('fits media in the Posts feed and uses the shared width for the grid', async ({ page, viewport }) => {
  const available = viewport!.width;
  for (const grid of [false, true]) {
    await page.goto('/dev/preview/PostsOverview?chrome=0' + (grid ? '' : '&variant=list'));
    await expect(page.locator('.preview-toolbar')).toHaveCount(0);
    const posts = page.getByRole('region', { name: 'Posts by city' });
    await expect(posts).toHaveCSS('width', `${Math.min(available - 28, grid ? 1280 : 720)}px`);
    if (grid) {
      await expect(posts.locator('.post-grid').first()).toBeVisible();
    } else {
      await expect(posts.locator('.media-button').first()).toHaveCSS('width', `${Math.min(available - 28, 720) - 2}px`);
    }
  }
});
