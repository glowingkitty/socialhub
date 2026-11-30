import { expect, test } from '@playwright/test';

// Public posts seen without an account show each author's own username (never another name).
test('guest public posts show their own authors', async ({ page }) => {
  await page.goto('/dev/preview/pages/PostsPage?chrome=0&variant=guest');
  const list = page.getByRole('region', { name: 'Public posts' });
  await expect(list.locator('.post-card')).toHaveCount(2);
  await expect(list.locator('.post-card .author strong')).toHaveText(['harbourlight', 'paperfox']);
});
