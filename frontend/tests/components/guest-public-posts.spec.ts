import { expect, test } from '@playwright/test';

// Public posts seen without an account show each author's own username (never another name).
test('guest public posts show their own authors', async ({ page }) => {
  await page.goto('/dev/preview/pages/PostsPage?chrome=0&variant=guest');
  const list = page.getByRole('region', { name: 'Public posts' });
  await expect(list.locator('.post-card')).toHaveCount(2);
  await expect(list.locator('.post-card .author strong')).toHaveText(['harbourlight', 'paperfox']);
});

test('the author row has no background or shadow, also when it cannot be tapped', async ({ page }) => {
  await page.goto('/dev/preview/pages/PostsPage?chrome=0&variant=guest');
  const author = page.getByRole('region', { name: 'Public posts' }).locator('.post-card .author').first();
  const style = await author.evaluate((element) => { const s = getComputedStyle(element); return { bg: s.backgroundColor, filter: s.filter, shadow: s.boxShadow }; });
  expect(style).toEqual({ bg: 'rgba(0, 0, 0, 0)', filter: 'none', shadow: 'none' });
});
