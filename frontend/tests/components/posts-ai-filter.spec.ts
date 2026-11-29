import { expect, test } from '@playwright/test';

test('the latest own post with AI media is collapsed with its label, not hidden', async ({ page }) => {
  await page.goto('/dev/preview/PostsOverview?chrome=0&variant=aiFilterPinned');
  const collapsed = page.locator('[data-pinned-collapsed]');
  await expect(collapsed).toContainText('Hidden by your filter: this post has AI media.');
  await expect(collapsed.locator('[data-media-badge="ai"]')).toBeVisible();
  await expect(page.locator('.ai-hidden-note')).toHaveText(/^3 posts with AI media hidden/);
  await collapsed.getByRole('button', { name: 'Show post' }).click();
  await expect(page.locator('[data-pinned-post] article.post-card')).toBeVisible();
});
