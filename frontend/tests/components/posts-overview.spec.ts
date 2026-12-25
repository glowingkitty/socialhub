import { expect, test } from '@playwright/test';
import { pageMargin } from '../post-views';
import { inNewLook } from '../refined';

test('fits media in the Posts feed and uses the shared width for the grid', async ({ page, viewport }) => {
  const available = viewport!.width;
  for (const grid of [false, true]) {
    await page.goto('/dev/preview/PostsOverview?chrome=0' + (grid ? '' : '&variant=list'));
    await expect(page.locator('.preview-toolbar')).toHaveCount(0);
    const posts = page.getByRole('region', { name: 'Posts by city' });
    const inside = available - 2 * await pageMargin(page);
    await expect(posts).toHaveCSS('width', `${Math.min(inside, grid ? 1280 : 720)}px`);
    if (grid) {
      await expect(posts.locator('.post-grid').first()).toBeVisible();
    } else {
      await expect(posts.locator('.media-button').first()).toHaveCSS('width', `${Math.min(inside, 720) - (await inNewLook(page) ? 0 : 2)}px`);
    }
  }
});
