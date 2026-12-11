import { expect, test } from '@playwright/test';

test('pin and unpin a post from the owner’s profile', async ({ page }) => {
  await page.goto('/profile');
  await page.getByRole('tab', { name: 'Posts', exact: true }).click();
  const post = page.locator('[data-post-id="my-workbench-update"]');
  await post.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Pin to profile' }).click();
  const pinned = page.getByRole('region', { name: 'Pinned posts' });
  await expect(pinned.locator(post)).toBeVisible();
  await expect(post).toHaveCount(1);

  await page.reload();
  await page.getByRole('tab', { name: 'Posts', exact: true }).click();
  await expect(pinned.locator(post)).toBeVisible();
  await post.getByRole('button', { name: 'Post options' }).click();
  await page.getByRole('menuitem', { name: 'Unpin from profile' }).click();
  await expect(pinned).toHaveCount(0);
  await expect(post).toHaveCount(1);
});
